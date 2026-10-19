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

interface ItemCarrito {
  producto_id: string;
  variante_id?: string;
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

  async crearVenta(
    items: ItemCarrito[],
    pagos: PagoInput[],
    userId: string,
    descuentoGlobal = 0,
    observaciones?: string
  ) {
    // Verificar caja abierta del usuario
    const caja = await this.cajaRepo.findOne({
      where: { usuario_id: userId, estado: 'ABIERTA' },
    });
    if (!caja) {
      throw new AppError('CAJA_CERRADA', 'Debe abrir la caja antes de registrar ventas', 400);
    }

    return AppDataSource.transaction(async (manager) => {
      const lockedCaja = await manager.findOne(Caja, {where:{id:caja.id,estado:'ABIERTA'},loadEagerRelations:false, lock:{mode:'pessimistic_write'}});
      if (!lockedCaja) throw new AppError('CAJA_CERRADA','La caja ya fue cerrada',409);
      const enabled = await manager.query('SELECT metodo FROM metodos_pago_habilitados');
      if (pagos.some(p => !enabled.some((e:any) => e.metodo === p.metodo_pago))) throw new AppError('PAGO_INVALIDO','Método de pago deshabilitado',400);
      let subtotalVenta = 0;
      let impuestoVenta = 0;
      const ventaItems: VentaItem[] = [];
      const ventaId = randomUUID();

      for (const item of [...items].sort((a,b)=>a.producto_id.localeCompare(b.producto_id))) {
        const producto = await manager.findOne(Producto, {
          where: { id: item.producto_id, activo: true, deleted_at: IsNull() as any },
          loadEagerRelations:false, lock: { mode: 'pessimistic_write' },
        });
        if (!producto) {
          throw new AppError('PRODUCTO_NO_ENCONTRADO', `Producto ${item.producto_id} no encontrado`, 404);
        }
        if (Number(producto.stock_actual) < item.cantidad) {
          throw new AppError(
            'STOCK_INSUFICIENTE',
            `Stock insuficiente para ${producto.nombre}. Disponible: ${producto.stock_actual}`,
            400
          );
        }

        const descItem     = item.descuento_item || 0;
        if (descItem > Number(producto.precio_venta)) throw new AppError('DESCUENTO_INVALIDO','El descuento supera el precio',400);
        const precioFinal  = Number(producto.precio_venta) - descItem;
        const subtotalItem = precioFinal * item.cantidad;
        // El precio publicado es el importe final: no se añade ningún impuesto.
        const impuestoItem = 0;

        subtotalVenta += subtotalItem;
        impuestoVenta += impuestoItem;

        // Descontar stock
        const stockAnterior = Number(producto.stock_actual);

        // Registrar movimiento kardex
        const mov = manager.create(MovimientoInventario, {
          producto_id:     producto.id,
          usuario_id:      userId,
          venta_id:        ventaId,
          tipo_movimiento: 'VENTA',
          cantidad_cambio: -item.cantidad,
          stock_anterior:  stockAnterior,
          stock_resultante: stockAnterior - item.cantidad,
          precio_costo:    Number(producto.precio_compra),
          observacion:     'Venta POS',
        });
        await manager.save(MovimientoInventario, mov);

        const ventaItem = manager.create(VentaItem, {
          producto_id:     producto.id,
          variante_id:     item.variante_id,
          nombre_producto: producto.nombre,
          codigo_barras:   producto.codigo_barras,
          cantidad:        item.cantidad,
          precio_unitario: Number(producto.precio_venta),
          precio_costo:    Number(producto.precio_compra),
          descuento_item:  descItem,
          subtotal:        subtotalItem,
          impuesto_item:   impuestoItem,
        });
        ventaItems.push(ventaItem);
      }

      const descuentoMonto = descuentoGlobal > 0 ? subtotalVenta * (descuentoGlobal / 100) : 0;
      const totalVenta = Math.round((subtotalVenta - descuentoMonto + impuestoVenta)*100)/100;
      const totalPagado = Math.round(pagos.reduce((s,p)=>s+p.monto,0)*100)/100;
      const vuelto = Math.round((totalPagado-totalVenta)*100)/100;
      const efectivo = pagos.filter(p=>p.metodo_pago==='EFECTIVO').reduce((s,p)=>s+p.monto,0);
      if (vuelto < 0 || vuelto > efectivo) throw new AppError('PAGO_INVALIDO','Pago insuficiente o excedente no efectivo',400);
      let pendienteVuelto = vuelto;
      const pagosNetos = pagos.map(p=>{const resta=p.metodo_pago==='EFECTIVO'?Math.min(p.monto,pendienteVuelto):0;pendienteVuelto-=resta;return {...p,monto:Math.round((p.monto-resta)*100)/100};});

      // Generar número de recibo
      const [sequence] = await manager.query("SELECT nextval('recibo_secuencia') AS value");
      const numeroRecibo = `REC-${new Date().getFullYear()}-${String(sequence.value).padStart(5, '0')}`;

      const venta = manager.create(Venta, {
        id:              ventaId,
        caja_id:         caja.id,
        usuario_id:      userId,
        numero_recibo:   numeroRecibo,
        subtotal:        subtotalVenta,
        descuento_monto: descuentoMonto,
        impuesto_monto:  impuestoVenta,
        total:           totalVenta,
        observaciones,
        items: ventaItems,
        pagos: pagosNetos.filter(p=>p.monto>0).map(p => ({
          metodo_pago: p.metodo_pago,
          monto:       p.monto,
          referencia:  p.referencia,
        })) as Pago[],
      });

      const saved = await manager.save(Venta, venta);

      // Calcular vuelto (efectivo)

      return { ...saved, vuelto };
    });
  }

  async listar(params: { page: number; limit: number; vendedorId?: string; desde?: string; hasta?: string }) {
    const { page = 1, limit = 25, vendedorId, desde, hasta } = params;
    const qb = this.ventaRepo.createQueryBuilder('v')
      .leftJoinAndSelect('v.usuario', 'u')
      .leftJoinAndSelect('v.items', 'i')
      .orderBy('v.created_at', 'DESC');

    if (vendedorId) qb.andWhere('v.usuario_id = :vendedorId', { vendedorId });
    if (desde)      qb.andWhere('v.created_at >= :desde', { desde });
    if (hasta)      qb.andWhere('v.created_at <= :hasta', { hasta });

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
