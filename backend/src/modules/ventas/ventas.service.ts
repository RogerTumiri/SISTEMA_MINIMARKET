import { AppDataSource } from '@database/data-source';
import { Venta } from '@database/entities/venta.entity';
import { VentaItem } from '@database/entities/venta-item.entity';
import { Pago } from '@database/entities/pago.entity';
import { Producto } from '@database/entities/producto.entity';
import { MovimientoInventario } from '@database/entities/movimiento-inventario.entity';
import { Caja } from '@database/entities/caja.entity';
import { AppError } from '@shared/utils/AppError';
import { IsNull } from 'typeorm';
import { requestContext } from '@modules/auditoria/audit';
import { randomUUID } from 'crypto';
import {
  toCents, toMilli, toE4, centsToDecimal, milliToDecimal, e4ToDecimal, lineAmountCents, divideRounded, productLabel,
} from '@shared/utils/costing';

interface ItemCarrito {
  producto_id: string;
  variante_id?: string;
  /** Paquete o caja vendido completo: "cantidad" cuenta presentaciones. */
  presentacion_id?: string;
  cantidad: number;
  descuento_item?: number;
}

interface PagoInput {
  metodo_pago: string;
  monto: number;
  referencia?: string;
}

export class VentasService {
  private ventaRepo = AppDataSource.getRepository(Venta);
  private productoRepo = AppDataSource.getRepository(Producto);
  private cajaRepo = AppDataSource.getRepository(Caja);

  private async existente(clave: string) {
    const previa = await this.ventaRepo.findOne({ where: { clave_idempotencia: clave }, relations: ['items', 'pagos'] });
    return previa ? { ...previa, vuelto: 0, duplicada: true } : null;
  }

  async crearVenta(
    items: ItemCarrito[],
    pagos: PagoInput[],
    userId: string,
    descuentoGlobal = 0,
    observaciones?: string,
    claveIdempotencia?: string,
  ) {
    // Verificar caja abierta del usuario
    const caja = await this.cajaRepo.findOne({
      where: { usuario_id: userId, estado: 'ABIERTA' },
    });
    if (!caja) {
      throw new AppError('CAJA_CERRADA', 'Debe abrir la caja antes de registrar ventas', 400);
    }

    return AppDataSource.transaction(async (manager) => {
      // Doble clic o reintento de red: la misma clave devuelve la venta ya
      // registrada. El candado serializa dos envíos simultáneos de un cobro.
      if (claveIdempotencia) {
        await manager.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))', ['venta:' + claveIdempotencia]);
        const previa = await this.existente(claveIdempotencia);
        if (previa) return previa;
      }
      const lockedCaja = await manager.findOne(Caja, {where:{id:caja.id,estado:'ABIERTA'},loadEagerRelations:false, lock:{mode:'pessimistic_write'}});
      if (!lockedCaja) throw new AppError('CAJA_CERRADA','La caja ya fue cerrada',409);
      const enabled = await manager.query('SELECT metodo FROM metodos_pago_habilitados');
      if (pagos.some(p => !enabled.some((e:any) => e.metodo === p.metodo_pago))) throw new AppError('PAGO_INVALIDO','Método de pago deshabilitado',400);
      let subtotalCents = 0n;
      const ventaItems: VentaItem[] = [];
      const ventaId = randomUUID();

      for (const item of [...items].sort((a,b)=>a.producto_id.localeCompare(b.producto_id))) {
        // Fila bloqueada y releída en cada línea: el stock se comprueba al cobrar,
        // con lo que ya descontaron las líneas anteriores de esta misma venta.
        const producto = await manager.findOne(Producto, {
          where: { id: item.producto_id, activo: true, deleted_at: IsNull() as any },
          loadEagerRelations:false, lock: { mode: 'pessimistic_write' },
        });
        if (!producto) {
          throw new AppError('PRODUCTO_NO_ENCONTRADO', `Producto ${item.producto_id} no encontrado`, 404);
        }
        if (producto.stock_requiere_conteo || producto.precio_requiere_confirmacion || producto.unidad_medida_id === null)
          throw new AppError('CATALOGO_PENDIENTE', 'Confirma unidad, precio vigente y conteo físico del producto importado antes de vender.',409);
        const nombre = productLabel(producto);
        let pack: any = null;
        if (item.presentacion_id) {
          [pack] = await manager.query('SELECT id,nombre,unidades,precio_venta FROM producto_presentaciones WHERE id=$1 AND producto_id=$2 AND activo',
            [item.presentacion_id, producto.id]);
          if (!pack) throw new AppError('PRESENTACION_NO_ENCONTRADA', `La presentación de ${nombre} ya no está disponible`, 404);
        }
        // Cantidad vendida (presentaciones o unidades) y su equivalencia en unidades base.
        const soldMilli = toMilli(item.cantidad);
        const baseProduct = pack ? soldMilli * toMilli(pack.unidades) : soldMilli * 1000n;
        if (soldMilli <= 0n || baseProduct % 1000n !== 0n) throw new AppError('VALIDACION', `Cantidad inválida para ${nombre}`, 400);
        const baseMilli = baseProduct / 1000n;
        const stockMilli = toMilli(producto.stock_actual);
        if (stockMilli < baseMilli) {
          throw new AppError(
            'STOCK_INSUFICIENTE',
              `Stock insuficiente para ${nombre}. Disponible: ${Number(producto.stock_actual)}`,
            400, { producto_id: producto.id, disponible: Number(producto.stock_actual) }
          );
        }

        // Precio siempre desde la base: el de la unidad o el del paquete.
        const priceCents = toCents(pack ? pack.precio_venta : producto.precio_venta);
        const discountCents = toCents(item.descuento_item || 0);
        if (discountCents > priceCents) throw new AppError('DESCUENTO_INVALIDO','El descuento supera el precio',400);
        const lineCents = lineAmountCents(soldMilli, priceCents - discountCents);
        subtotalCents += lineCents;
        // Por unidad base, para que reportes y predicción usen una sola unidad.
        const unitPriceCents = pack ? divideRounded(priceCents * 1000n, toMilli(pack.unidades)) : priceCents;
        const unitDiscountCents = pack ? divideRounded(discountCents * 1000n, toMilli(pack.unidades)) : discountCents;
        // Costo promedio vigente al vender; sin costo registrado queda NULL (no se inventa).
        const costE4 = producto.costo_promedio != null ? toE4(producto.costo_promedio)
          : Number(producto.precio_compra) > 0 ? toE4(producto.precio_compra) : null;

        await manager.save(MovimientoInventario, manager.create(MovimientoInventario, {
          producto_id:     producto.id,
          usuario_id:      userId,
          venta_id:        ventaId,
          tipo_movimiento: 'VENTA',
          cantidad_cambio: milliToDecimal(-baseMilli) as any,
          stock_anterior:  milliToDecimal(stockMilli) as any,
          stock_resultante: milliToDecimal(stockMilli - baseMilli) as any,
          precio_costo:    costE4 === null ? undefined : centsToDecimal(divideRounded(costE4, 100n)) as any,
          observacion:     pack ? `Venta POS: ${Number(item.cantidad)} × ${pack.nombre}` : 'Venta POS',
        }));

        ventaItems.push(manager.create(VentaItem, {
          producto_id:     producto.id,
          variante_id:     item.variante_id,
          nombre_producto: nombre,
          codigo_barras:   producto.codigo_barras,
          cantidad:        milliToDecimal(baseMilli) as any,
          precio_unitario: centsToDecimal(unitPriceCents) as any,
          precio_costo:    centsToDecimal(costE4 === null ? 0n : divideRounded(costE4, 100n)) as any,
          costo_unitario:  costE4 === null ? null : e4ToDecimal(costE4),
          descuento_item:  centsToDecimal(unitDiscountCents > unitPriceCents ? unitPriceCents : unitDiscountCents) as any,
          subtotal:        centsToDecimal(lineCents) as any,
          impuesto_item:   0,
          ...(pack ? {
            presentacion_id: pack.id, presentacion_nombre: pack.nombre,
            presentacion_cantidad: milliToDecimal(soldMilli), unidades_por_presentacion: milliToDecimal(toMilli(pack.unidades)),
            precio_presentacion: centsToDecimal(priceCents),
          } : {}),
        }));
      }

      // El precio publicado es el importe final: no se añade ningún impuesto.
      const discountTotalCents = descuentoGlobal > 0 ? divideRounded(subtotalCents * toCents(descuentoGlobal), 10000n) : 0n;
      const totalCents = subtotalCents - discountTotalCents;
      const paidCents = pagos.reduce((s,p)=>s+toCents(p.monto),0n);
      const changeCents = paidCents - totalCents;
      const cashCents = pagos.filter(p=>p.metodo_pago==='EFECTIVO').reduce((s,p)=>s+toCents(p.monto),0n);
      if (changeCents < 0n || changeCents > cashCents) throw new AppError('PAGO_INVALIDO','Pago insuficiente o excedente no efectivo',400);
      let pendingChange = changeCents;
      const pagosNetos = pagos.map(p=>{
        const amount = toCents(p.monto);
        const back = p.metodo_pago==='EFECTIVO' ? (amount < pendingChange ? amount : pendingChange) : 0n;
        pendingChange -= back;
        return {...p, cents: amount - back};
      });

      // Generar número de recibo
      const [sequence] = await manager.query("SELECT nextval('recibo_secuencia') AS value");
      const numeroRecibo = `REC-${new Date().getFullYear()}-${String(sequence.value).padStart(5, '0')}`;

      const venta = manager.create(Venta, {
        id:              ventaId,
        caja_id:         caja.id,
        usuario_id:      userId,
        numero_recibo:   numeroRecibo,
        subtotal:        centsToDecimal(subtotalCents) as any,
        descuento_monto: centsToDecimal(discountTotalCents) as any,
        impuesto_monto:  0,
        total:           centsToDecimal(totalCents) as any,
        observaciones,
        clave_idempotencia: claveIdempotencia || null,
        items: ventaItems,
        pagos: pagosNetos.filter(p=>p.cents>0n).map(p => ({
          metodo_pago: p.metodo_pago,
          monto:       centsToDecimal(p.cents),
          referencia:  p.referencia,
        })) as any as Pago[],
      });

      const saved = await manager.save(Venta, venta);
      return { ...saved, vuelto: Number(centsToDecimal(changeCents)), duplicada: false };
    });
  }

  async listar(params: { page: number; limit: number; vendedorId?: string; desde?: string; hasta?: string; origen?: string }) {
    const { page = 1, limit = 25, vendedorId, desde, hasta, origen } = params;
    const qb = this.ventaRepo.createQueryBuilder('v')
      .leftJoinAndSelect('v.usuario', 'u')
      .leftJoinAndSelect('v.items', 'i')
      .orderBy('v.created_at', 'DESC');

    qb.andWhere('NOT EXISTS (SELECT 1 FROM datos_demo_retirados d WHERE d.venta_id=v.id)');
    if (vendedorId) qb.andWhere('v.usuario_id = :vendedorId', { vendedorId });
    if (desde)      qb.andWhere('v.created_at >= :desde', { desde });
    if (hasta)      qb.andWhere('v.created_at <= :hasta', { hasta });
    if (origen === 'real')     qb.andWhere('v.es_simulada = false');
    if (origen === 'simulado') qb.andWhere('v.es_simulada = true');

    const total = await qb.getCount();
    const data  = await qb.skip((page - 1) * limit).take(limit).getMany();
    return { data, meta: { total, page, limit, totalPages: Math.ceil(total / limit) } };
  }

  async obtener(id: string) {
    const v = await this.ventaRepo.findOne({
      where: { id },
      relations: ['usuario', 'caja', 'items', 'pagos'],
    });
    if (!v) throw new AppError('VENTA_NO_ENCONTRADA', 'Venta no encontrada', 404);
    const ctx=requestContext.getStore();
    if(ctx?.userId){
      const [user]=await AppDataSource.query('SELECT r.nombre FROM usuarios u JOIN roles r ON r.id=u.rol_id WHERE u.id=$1',[ctx.userId]);
      if(user?.nombre==='VENDEDOR' && v.usuario_id!==ctx.userId)throw new AppError('SIN_PERMISOS','Sólo puedes consultar tus ventas',403);
    }
    return v;
  }

  async anular(id: string, motivo: string, adminId: string) {
    const venta = await this.obtener(id);
    if (venta.es_simulada) {
      throw new AppError('VENTA_SIMULADA', 'Esta venta pertenece al historial de demostración y no modifica el stock físico. Retira el lote de simulación desde su herramienta de carga.', 409);
    }
    if (venta.estado === 'ANULADA') {
      throw new AppError('VENTA_YA_ANULADA', 'La venta ya está anulada', 400);
    }

    return AppDataSource.transaction(async (manager) => {
      const locked = await manager.findOne(Venta,{where:{id},loadEagerRelations:false, lock:{mode:'pessimistic_write'}});
      if(!locked || locked.estado==='ANULADA')throw new AppError('VENTA_YA_ANULADA','La venta ya está anulada',409);
      // Restaurar stock de cada ítem
      for (const item of venta.items) {
        const producto = await manager.findOne(Producto, { where: { id: item.producto_id }, loadEagerRelations:false, lock:{mode:'pessimistic_write'} });
        if (producto) {
          const stockAnterior = Number(producto.stock_actual);
          await manager.save(MovimientoInventario, manager.create(MovimientoInventario, {
            producto_id:      producto.id,
            usuario_id:       adminId,
            tipo_movimiento:  'DEVOLUCION',
            referencia_id:    venta.id,
            venta_id:         venta.id,
            referencia_tipo:  'VENTA',
            cantidad_cambio:  Number(item.cantidad),
            stock_anterior:   stockAnterior,
            stock_resultante: stockAnterior + Number(item.cantidad),
            observacion:      `Anulación venta ${venta.numero_recibo}`,
          }));
        }
      }

      await manager.update(Venta, id, {
        estado:           'ANULADA',
        motivo_anulacion: motivo,
        anulada_por:      adminId,
        anulada_en:       new Date(),
      });

      return { message: 'Venta anulada exitosamente' };
    });
  }
}
