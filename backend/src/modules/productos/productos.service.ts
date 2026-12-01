import { normalizeBarcode, barcodeVariants, validGtin } from './barcode';
import { AppDataSource } from '@database/data-source';
import { Producto } from '@database/entities/producto.entity';
import { MovimientoInventario } from '@database/entities/movimiento-inventario.entity';
import { AppError } from '@shared/utils/AppError';
import { IsNull, Not, In } from 'typeorm';
import { requestContext } from '@modules/auditoria/audit';
import { productLabel, toE4, e4ToDecimal } from '@shared/utils/costing';

interface ProductoFilterParams {
  page?: number;
  limit?: number;
  search?: string;
  categoriaId?: number;
  proveedorId?: string;
  stockBajo?: boolean;
  fotoPendiente?: boolean;
  activo?: boolean;
  orderBy?: string;
  order?: 'asc' | 'desc';
}

export interface PresentacionInput { id?: string; nombre: string; unidades: number; precio_venta: number; codigo_barras?: string | null }
type ProductoInput = Partial<Producto> & { stock_inicial?: number; motivo_stock_inicial?: string; presentaciones?: PresentacionInput[] };

const SEARCH_TEXT = "normalize_product_name(p.nombre||' '||coalesce(p.presentacion,''))";
/** Cada palabra debe aparecer en el nombre con tamaño, o el texto en el código de barras. */
export function searchTokens(search?: string) {
  return String(search || '').trim().split(/\s+/).filter(Boolean).slice(0, 6);
}
const stockState = (stock: number, minimum: number) =>
  stock <= 0 ? 'AGOTADO' : stock <= minimum ? 'BAJO' : 'NORMAL';

export class ProductosService {
  private repo = AppDataSource.getRepository(Producto);
  private movRepo = AppDataSource.getRepository(MovimientoInventario);

  async imagen(id:string,url:string|null) {
    const p=await this.obtenerEntidad(id);
    const previous=p.imagen_url;
    // Una foto subida por el usuario es real; al quitarla vuelve a quedar pendiente.
    await this.repo.update(id,{imagen_url:url as any,imagen_ilustrativa:false});
    return {previous,producto:await this.obtener(id)};
  }

  async duplicado(nombre:string,excludeId?:string,presentacion?:string|null) {
    const [found]=await AppDataSource.query('SELECT * FROM find_product_size_duplicate($1,$2,$3)',[nombre,presentacion||null,excludeId||null]);
    return found || null;
  }
  private async validarNombre(nombre:string,presentacion?:string|null,excludeId?:string) {
    const found=await this.duplicado(nombre,excludeId,presentacion);
    if(found)throw new AppError('PRODUCTO_DUPLICADO',
      presentacion?'Ya existe este producto con ese tamaño':'Este producto ya existe. Si es otro tamaño, indícalo en "Tamaño o contenido".',409,found,'nombre');
  }
  async reactivar(id:string) {
    const product=await this.repo.findOne({where:{id},withDeleted:true,loadEagerRelations:false,lock:{mode:'pessimistic_write'}});
    if(!product)throw new AppError('PRODUCTO_NO_ENCONTRADO','Producto no encontrado',404);
    await this.validarNombre(product.nombre,product.presentacion,id);
    await this.validarCodigo(product.codigo_barras, id);
    await this.repo.restore(id);await this.repo.update(id,{activo:true});return this.obtener(id);
  }

  async listar(params: ProductoFilterParams) {
    const {
      page = 1, limit = 25, search, categoriaId, proveedorId,
      stockBajo, fotoPendiente, activo = true, orderBy = 'nombre', order = 'asc',
    } = params;

    const qb = this.repo.createQueryBuilder('p')
      .leftJoinAndSelect('p.categoria', 'cat')
      .leftJoinAndSelect('p.proveedor', 'prov')
      .leftJoinAndSelect('p.unidad_medida', 'um')
      .where('p.deleted_at IS NULL')
      .andWhere('p.activo = :activo', { activo });

    const tokens = searchTokens(search);
    if (tokens.length) {
      const byName = tokens.map((_, i) => `${SEARCH_TEXT} LIKE '%'||normalize_product_name(:t${i})||'%'`).join(' AND ');
      qb.andWhere(`((${byName}) OR p.codigo_barras ILIKE :code)`,
        { ...Object.fromEntries(tokens.map((t, i) => [`t${i}`, t])), code: `%${String(search).trim()}%` });
    }
    if (categoriaId) qb.andWhere('p.categoria_id = :categoriaId', { categoriaId });
    if (proveedorId)  qb.andWhere('p.proveedor_id = :proveedorId', { proveedorId });
    if (stockBajo)    qb.andWhere('p.stock_actual <= p.stock_minimo');
    if (fotoPendiente) qb.andWhere('(p.imagen_url IS NULL OR p.imagen_ilustrativa)');

    const allowedOrder = ['nombre', 'precio_venta', 'stock_actual', 'created_at'];
    const safeOrder = allowedOrder.includes(orderBy) ? `p.${orderBy}` : 'p.nombre';
    qb.orderBy(safeOrder, String(order).toUpperCase() === 'DESC' ? 'DESC' : 'ASC').addOrderBy('p.presentacion', 'ASC', 'NULLS FIRST');

    const total = await qb.getCount();
    const data = await qb.skip((page - 1) * limit).take(limit).getMany();
    const packs = await this.presentaciones(data.map(p => p.id));
    const [{ pendientes }] = await AppDataSource.query(`SELECT count(*)::int AS pendientes FROM productos
      WHERE deleted_at IS NULL AND activo AND (imagen_url IS NULL OR imagen_ilustrativa)`);

    return {
      data: data.map(p => this.toDto(p, packs.get(p.id))),
      meta: {
        total,
        page,
        limit,
        totalPages: Math.ceil(total / limit),
        hasNextPage: page * limit < total,
        hasPrevPage: page > 1,
        fotosPendientes: pendientes,
      },
    };
  }

  /**
   * Catálogo liviano del punto de venta. Las categorías salen de la tabla
   * `categorias`; "Frecuentes" son los más vendidos en ventas reales de 60 días.
   */
  async catalogo(params: { filtro?: string; categoriaId?: number; search?: string; page?: number; limit?: number }) {
    const page = Math.max(1, params.page || 1), limit = Math.min(Math.max(1, params.limit || 60), 200);
    const where = ['p.deleted_at IS NULL', 'p.activo'];
    const args: any[] = [];
    const tokens = searchTokens(params.search);
    if (tokens.length) {
      const byName = tokens.map(t => { args.push(t); return `${SEARCH_TEXT} LIKE '%'||normalize_product_name($${args.length})||'%'`; }).join(' AND ');
      args.push(`%${String(params.search).trim()}%`);
      where.push(`((${byName}) OR p.codigo_barras ILIKE $${args.length}
        OR EXISTS(SELECT 1 FROM producto_presentaciones pp WHERE pp.producto_id=p.id AND pp.activo AND pp.codigo_barras ILIKE $${args.length}))`);
    }
    if (params.categoriaId) { args.push(params.categoriaId); where.push(`p.categoria_id=$${args.length}`); }
    const frequent = params.filtro === 'frecuentes';
    if (frequent) where.push('f.unidades>0');
    const from = `FROM productos p LEFT JOIN unidades_medida u ON u.id=p.unidad_medida_id
      LEFT JOIN (SELECT producto_id,sum(cantidad) unidades FROM ventas_analiticas
        WHERE fecha >= (now() AT TIME ZONE 'America/La_Paz')::date-60 GROUP BY 1) f ON f.producto_id=p.id
      WHERE ${where.join(' AND ')}`;
    // Solo fragmentos constantes componen el SQL; todo valor viaja como parámetro.
    const countSql = 'SELECT count(*)::int AS total ' + from;
    const [{ total }] = await AppDataSource.query(countSql, args);
    const listSql = 'SELECT p.id,p.nombre,p.presentacion,p.codigo_barras,p.precio_venta,p.stock_actual,p.stock_minimo,' +
      'p.imagen_url,p.imagen_ilustrativa,p.categoria_id,p.stock_requiere_conteo,p.precio_requiere_confirmacion,p.precio_referencia_fecha,u.simbolo AS unidad ' + from +
      ' ORDER BY ' + (frequent ? 'f.unidades DESC,' : '') + ' normalize_product_name(p.nombre), p.presentacion NULLS FIRST, p.id' +
      ' LIMIT $' + (args.length + 1) + ' OFFSET $' + (args.length + 2);
    const rows = await AppDataSource.query(listSql, [...args, limit, (page - 1) * limit]);
    const packs = await this.presentaciones(rows.map((r: any) => r.id));
    return {
      data: rows.map((r: any) => ({
        id: r.id, nombre: r.nombre, presentacion: r.presentacion, nombre_completo: productLabel(r),
        codigo_barras: r.codigo_barras, precio_venta: Number(r.precio_venta), stock_actual: r.stock_requiere_conteo ? null : Number(r.stock_actual),
        stock_requiere_conteo: r.stock_requiere_conteo, precio_requiere_confirmacion: r.precio_requiere_confirmacion,
        precio_referencia_fecha: r.precio_referencia_fecha,
        estado_stock: r.stock_requiere_conteo ? 'POR_CONTAR' : stockState(Number(r.stock_actual), Number(r.stock_minimo)),
        imagen_url: r.imagen_url, imagen_ilustrativa: r.imagen_ilustrativa, categoria_id: r.categoria_id, unidad_medida: r.unidad,
        presentaciones: packs.get(r.id) || [],
      })),
      meta: { total, page, limit, hasNextPage: page * limit < total },
    };
  }

  private async presentaciones(ids: string[]) {
    const result = new Map<string, any[]>();
    if (!ids.length) return result;
    const rows = await AppDataSource.query(`SELECT id,producto_id,nombre,unidades,precio_venta,codigo_barras FROM producto_presentaciones
      WHERE activo AND producto_id=ANY($1::uuid[]) ORDER BY unidades,nombre`, [ids]);
    for (const r of rows) {
      const list = result.get(r.producto_id) || [];
      list.push({ id: r.id, nombre: r.nombre, unidades: Number(r.unidades), precio_venta: Number(r.precio_venta), codigo_barras: r.codigo_barras });
      result.set(r.producto_id, list);
    }
    return result;
  }

  async buscarPorBarcode(codigo: string) {
    const variants = barcodeVariants(codigo);
    const matches = await this.repo.find({
      where: { codigo_barras: In(variants), activo: true, deleted_at: IsNull() as any },
    });
    const packs = await AppDataSource.query(`SELECT pp.id,pp.producto_id,pp.nombre,pp.unidades,pp.precio_venta,pp.codigo_barras
      FROM producto_presentaciones pp JOIN productos p ON p.id=pp.producto_id
      WHERE pp.activo AND p.activo AND p.deleted_at IS NULL AND pp.codigo_barras=ANY($1::text[])`, [variants]);
    if (matches.length + packs.length > 1) throw new AppError('CODIGO_AMBIGUO', 'Hay varios productos con códigos GTIN equivalentes. Corrige el catálogo antes de vender.', 409);
    const pack = packs[0];
    const p = matches[0] || (pack && await this.repo.findOne({ where: { id: pack.producto_id } }));
    if (!p) throw new AppError('PRODUCTO_NO_ENCONTRADO', `Código ${codigo} no registrado`, 404);
    const all = (await this.presentaciones([p.id])).get(p.id) || [];
    return {
      id: p.id,
      nombre: p.nombre,
      presentacion: p.presentacion || null,
      nombre_completo: productLabel(p),
      codigo_barras: p.codigo_barras,
      precio_venta: Number(p.precio_venta),
      precio_costo: p.costo_promedio == null && p.precio_compra == null ? null : Number(p.costo_promedio ?? p.precio_compra),
      stock_actual: p.stock_requiere_conteo ? null : Number(p.stock_actual),
      stock_requiere_conteo: p.stock_requiere_conteo,
      precio_requiere_confirmacion: p.precio_requiere_confirmacion,
      aplica_impuesto: p.aplica_impuesto,
      porcentaje_impuesto: Number(p.porcentaje_impuesto),
      unidad_medida: p.unidad_medida?.simbolo,
      imagen_url: p.imagen_url,
      estado_stock: stockState(Number(p.stock_actual), Number(p.stock_minimo)),
      presentaciones: all,
      // El código leído pertenece a un paquete: se vende esa presentación.
      presentacion_escaneada: pack ? { id: pack.id, nombre: pack.nombre, unidades: Number(pack.unidades), precio_venta: Number(pack.precio_venta) } : null,
    };
  }

  async obtener(id: string) {
    const p = await this.repo.findOne({
      where: { id, deleted_at: IsNull() as any },
      relations: ['categoria', 'proveedor', 'unidad_medida'],
    });
    if (!p) throw new AppError('PRODUCTO_NO_ENCONTRADO', 'Producto no encontrado', 404);
    const [{ compras }] = await AppDataSource.query(`SELECT count(*)::int AS compras FROM movimientos_inventario
      WHERE producto_id=$1 AND tipo_movimiento='COMPRA'`, [id]);
    return { ...this.toDto(p, (await this.presentaciones([id])).get(id)), tiene_compras: compras > 0 };
  }

  private async validarCodigo(raw: string | null | undefined, excludeId?: string, excludePackId?: string) {
    if (raw == null) return raw;
    const code = normalizeBarcode(raw);
    const context = requestContext.getStore()!;
    const identity = validGtin(code) ? code.padStart(14, '0') : code;
    // Serializes equivalent representations until the business transaction commits.
    await AppDataSource.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))',
      [`barcode:${context.companyId}:${context.branchId}:${identity}`]);
    const found = await this.repo.findOne({where: {codigo_barras: In(barcodeVariants(code)),
      ...(excludeId ? {id: Not(excludeId)} : {})}, withDeleted: true, loadEagerRelations: false});
    if (found) throw new AppError('CODIGO_DUPLICADO', 'Este código ya pertenece a otro producto de esta sucursal, incluso si está inactivo.', 409, undefined, 'codigo_barras');
    const [pack] = await AppDataSource.query(`SELECT id FROM producto_presentaciones WHERE activo AND codigo_barras=ANY($1::text[])
      AND ($2::uuid IS NULL OR id<>$2)`, [barcodeVariants(code), excludePackId || null]);
    if (pack) throw new AppError('CODIGO_DUPLICADO', 'Este código ya pertenece a un paquete o caja de otro producto.', 409, undefined, 'codigo_barras');
    return code;
  }

  /** Sincroniza los paquetes/cajas de venta: crea, actualiza y desactiva los que ya no vienen. */
  private async guardarPresentaciones(productoId: string, productCode: string | null | undefined, list: PresentacionInput[]) {
    const names = new Set<string>();
    for (const item of list) {
      const key = item.nombre.trim().toLowerCase();
      if (names.has(key)) throw new AppError('VALIDACION', `La presentación "${item.nombre}" está repetida`, 400);
      names.add(key);
    }
    const current: { id: string }[] = await AppDataSource.query('SELECT id FROM producto_presentaciones WHERE producto_id=$1 AND activo', [productoId]);
    const keep = new Set(list.map(i => i.id).filter(Boolean));
    for (const row of current) if (!keep.has(row.id))
      await AppDataSource.query('UPDATE producto_presentaciones SET activo=false,updated_at=now() WHERE id=$1', [row.id]);
    for (const item of list) {
      if (item.id && !current.some(c => c.id === item.id)) throw new AppError('VALIDACION', 'Presentación ajena al producto', 400);
      let code: string | null = null;
      if (item.codigo_barras) {
        code = (await this.validarCodigo(item.codigo_barras, undefined, item.id))!;
        if (productCode && barcodeVariants(code).includes(productCode))
          throw new AppError('CODIGO_DUPLICADO', 'El paquete necesita un código distinto al de la unidad', 409, undefined, 'codigo_barras');
      }
      if (item.id) await AppDataSource.query(`UPDATE producto_presentaciones SET nombre=$2,unidades=$3,precio_venta=$4,codigo_barras=$5,updated_at=now() WHERE id=$1`,
        [item.id, item.nombre.trim(), item.unidades, item.precio_venta, code]);
      else await AppDataSource.query(`INSERT INTO producto_presentaciones(producto_id,nombre,unidades,precio_venta,codigo_barras) VALUES($1,$2,$3,$4,$5)`,
        [productoId, item.nombre.trim(), item.unidades, item.precio_venta, code]);
    }
  }

  async crear(input: ProductoInput) {
    const { stock_inicial, motivo_stock_inicial, presentaciones, ...data } = input;
    data.presentacion = data.presentacion?.trim() || null;
    await this.validarNombre(data.nombre!, data.presentacion);
    if (data.codigo_barras != null) data.codigo_barras = (await this.validarCodigo(data.codigo_barras))!;
    const initial = Number(stock_inicial || 0);
    // El costo es opcional: si se indica uno de referencia queda como costo inicial;
    // si no, el producto no tiene costo hasta su primera compra (no se inventa).
    const cost = Number(data.precio_compra || 0);
    const p = await this.repo.save(this.repo.create({
      ...data, precio_compra: cost, stock_actual: 0,
      costo_promedio: cost > 0 ? e4ToDecimal(toE4(cost)) : null, ultimo_costo: cost > 0 ? e4ToDecimal(toE4(cost)) : null,
    }));
    if (presentaciones?.length) await this.guardarPresentaciones(p.id, p.codigo_barras, presentaciones);
    if (initial) await this.movRepo.save(this.movRepo.create({
      producto_id: p.id, usuario_id: requestContext.getStore()!.userId!, tipo_movimiento: 'AJUSTE_ENTRADA',
      cantidad_cambio: initial, stock_anterior: 0, stock_resultante: initial,
      precio_costo: cost > 0 ? cost : undefined, referencia_tipo: 'EXISTENCIA_INICIAL',
      observacion: `Existencia inicial: ${motivo_stock_inicial?.trim() || 'registro del producto'}`,
    }));
    return this.obtener(p.id);
  }

  async actualizar(id: string, input: ProductoInput, _usuarioId: string) {
    const { presentaciones, stock_inicial: _s, motivo_stock_inicial: _m, ...data } = input;
    const p = await this.obtenerEntidad(id);
    if (data.presentacion !== undefined) data.presentacion = data.presentacion?.trim() || null;
    const name = data.nombre ?? p.nombre, size = data.presentacion !== undefined ? data.presentacion : p.presentacion;
    if (name !== p.nombre || (size || null) !== (p.presentacion || null)) await this.validarNombre(name, size, id);
    if (data.codigo_barras != null) data.codigo_barras = (await this.validarCodigo(data.codigo_barras, id))!;
    if ((data as any).stock_actual !== undefined)
      throw new AppError('STOCK_SOLO_LECTURA', 'El stock no se edita en la ficha. Registra un ajuste de inventario con su motivo.', 400, undefined, 'stock_actual');
    if (data.precio_compra !== undefined && Number(data.precio_compra) !== Number(p.precio_compra)) {
      const [{ compras }] = await AppDataSource.query(`SELECT count(*)::int AS compras FROM movimientos_inventario WHERE producto_id=$1 AND tipo_movimiento='COMPRA'`, [id]);
      if (compras > 0) throw new AppError('COSTO_SOLO_LECTURA', 'El costo de este producto proviene de sus compras y no se edita en la ficha.', 400, undefined, 'precio_compra');
      const cost = Number(data.precio_compra);
      (data as any).costo_promedio = cost > 0 ? e4ToDecimal(toE4(cost)) : null;
      (data as any).ultimo_costo = cost > 0 ? e4ToDecimal(toE4(cost)) : null;
    }
    if (data.precio_venta !== undefined && (data.unidad_medida_id || p.unidad_medida_id)) data.precio_requiere_confirmacion = false;
    Object.assign(p, data, { updated_at: new Date() });
    await this.repo.save(p);
    if (presentaciones) await this.guardarPresentaciones(p.id, p.codigo_barras, presentaciones);
    return this.obtener(p.id);
  }

  async eliminar(_id: string) {
    throw new AppError('PRODUCTO_CON_HISTORIAL', 'Los productos permanecen en el catálogo para conservar su historial. Si no hay existencias, el stock debe quedar en 0.', 409);
  }

  async kardex(productoId: string, page = 1, limit = 50) {
    const [data, total] = await this.movRepo.findAndCount({
      where: [{ producto_id: productoId, referencia_tipo: IsNull() }, { producto_id: productoId, referencia_tipo: Not('DEMO_IA') }],
      relations: ['usuario'],
      order: { created_at: 'DESC' },
      skip: (page - 1) * limit,
      take: limit,
    });
    return { data, meta: { total, page, limit } };
  }

  private async obtenerEntidad(id: string): Promise<Producto> {
    const p = await this.repo.findOne({ where: { id, deleted_at: IsNull() as any }, loadEagerRelations:false, lock:{mode:'pessimistic_write'} });
    if (!p) throw new AppError('PRODUCTO_NO_ENCONTRADO', 'Producto no encontrado', 404);
    return p;
  }

  private toDto(p: Producto, presentaciones: any[] = []) {
    const average = p.costo_promedio == null ? null : Number(p.costo_promedio);
    return {
      id:                   p.id,
      codigo_barras:        p.codigo_barras,
      nombre:               p.nombre,
      presentacion:         p.presentacion || null,
      nombre_completo:      productLabel(p),
      descripcion:          p.descripcion,
      categoria:            p.categoria ? { id: p.categoria.id, nombre: p.categoria.nombre } : null,
      proveedor:            p.proveedor ? { id: p.proveedor.id, nombre_empresa: p.proveedor.nombre_empresa } : null,
      unidad_medida:        p.unidad_medida,
      precio_compra:        p.precio_compra == null ? null : Number(p.precio_compra),
      // Calculados por las compras; null cuando el producto aún no tiene costo.
      ultimo_costo:         p.ultimo_costo == null ? null : Number(p.ultimo_costo),
      costo_promedio:       average,
      precio_venta:         Number(p.precio_venta),
      margen_ganancia:      average && average > 0 ? Math.round((Number(p.precio_venta) - average) / average * 10000) / 100 : null,
      stock_actual:         p.stock_requiere_conteo ? null : Number(p.stock_actual),
      stock_requiere_conteo: p.stock_requiere_conteo,
      precio_requiere_confirmacion: p.precio_requiere_confirmacion,
      precio_referencia_fecha: p.precio_referencia_fecha,
      stock_minimo:         p.stock_minimo == null ? null : Number(p.stock_minimo),
      stock_maximo:         p.stock_maximo ? Number(p.stock_maximo) : null,
      estado_stock:         p.estado_stock,
      aplica_impuesto:      p.aplica_impuesto,
      porcentaje_impuesto:  Number(p.porcentaje_impuesto),
      imagen_url:           p.imagen_url,
      imagen_ilustrativa:   p.imagen_ilustrativa,
      activo:               p.activo,
      presentaciones,
      created_at:           p.created_at,
      updated_at:           p.updated_at,
    };
  }
}
