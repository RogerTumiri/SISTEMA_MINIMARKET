import {loadSalesReport,loadSalesDetail,parseOrigen} from './sales-report';
import {salesReportExcel,salesReportPdf} from './report-exports';
import { Router, Request, Response, NextFunction } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { AppDataSource } from '@database/data-source';
import { Venta } from '@database/entities/venta.entity';
import { Compra } from '@database/entities/compra.entity';
import { successResponse } from '@shared/utils/AppError';

const router = Router();

// GET /reportes/ventas
router.get('/ventas', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const desde = req.query.desde as string || new Date(new Date().setHours(0,0,0,0)).toISOString();
      const hasta = req.query.hasta as string || new Date().toISOString();

      // Indicadores de TODO el período; "ventas" es solo la primera página de recibos.
      return successResponse(res, await loadSalesReport(desde,hasta,parseOrigen(req.query.origen)));
    } catch (e) { next(e); }
  }
);

// GET /reportes/inventario
router.get('/inventario', authenticate, authorize('ADMINISTRADOR'),
  async (_req: Request, res: Response, next: NextFunction) => {
    try {
      // Agregado en PostgreSQL: el panel no necesita el catálogo completo.
      const [resumen] = await AppDataSource.query(`SELECT count(*)::int AS total_productos,
          coalesce(sum(stock_actual*costo_promedio),0)::numeric(14,2) AS valor_total_inventario,
          count(*) FILTER (WHERE NOT stock_requiere_conteo AND stock_actual<=stock_minimo)::int AS productos_bajo_minimo,
          count(*) FILTER (WHERE NOT stock_requiere_conteo AND stock_actual<=0)::int AS productos_sin_stock
        FROM productos WHERE activo AND deleted_at IS NULL`);
      const criticos = await AppDataSource.query(`SELECT p.id,
          CASE WHEN p.presentacion IS NULL THEN p.nombre ELSE p.nombre||' '||p.presentacion END AS nombre,
          p.stock_actual,p.stock_minimo,u.simbolo AS unidad,
          CASE WHEN p.stock_actual<=0 THEN 'SIN_STOCK' ELSE 'CRITICO' END AS estado
        FROM productos p JOIN unidades_medida u ON u.id=p.unidad_medida_id
        WHERE p.activo AND p.deleted_at IS NULL AND p.stock_actual<=p.stock_minimo
        ORDER BY p.stock_actual, normalize_product_name(p.nombre) LIMIT 50`);
      return successResponse(res, {
        resumen: { ...resumen, valor_total_inventario: Number(resumen.valor_total_inventario) },
        productos_criticos: criticos.map((p: any) => ({ ...p, stock_actual: Number(p.stock_actual), stock_minimo: Number(p.stock_minimo) })),
      });
    } catch (e) { next(e); }
  }
);

// GET /reportes/productos-top
router.get('/productos-top', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const desde = req.query.desde as string || new Date(new Date().setDate(1)).toISOString();
      const hasta = req.query.hasta as string || new Date().toISOString();

      const report = await loadSalesReport(desde,hasta,'real');
      const result = report.ventas_por_producto.slice(0,20).map((p:any)=>({producto_id:p.producto_id,nombre_producto:p.nombre,total_cantidad:p.unidades,total_monto:p.ingresos}));
      return successResponse(res, result);
    } catch (e) { next(e); }
  }
);

// GET /reportes/ganancias
router.get('/ganancias', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const desde = req.query.desde as string || new Date(new Date().setDate(1)).toISOString();
      const hasta = req.query.hasta as string || new Date().toISOString();

      const report = await loadSalesReport(desde,hasta,parseOrigen(req.query.origen));
      return successResponse(res, report.ganancias);
    } catch (e) { next(e); }
  }
);

// GET /reportes/caja-diaria
router.get('/caja-diaria', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const fecha = req.query.fecha as string || new Date().toISOString().split('T')[0];

      const result = await AppDataSource.query(`
        SELECT c.id, c.hora_apertura, c.hora_cierre, c.monto_apertura,
               c.monto_cierre, c.monto_esperado, c.diferencia, c.estado,
               u.nombre_completo as vendedor,
               COUNT(v.id) as total_ventas,
               COALESCE(SUM(v.total),0)::numeric as monto_total
        FROM cajas c
        JOIN usuarios u ON u.id = c.usuario_id
        LEFT JOIN ventas v ON v.caja_id = c.id AND v.estado = 'COMPLETADA' AND NOT v.es_simulada
        WHERE DATE(c.hora_apertura) = $1 AND (NOT EXISTS(SELECT 1 FROM ventas dv WHERE dv.caja_id=c.id AND dv.es_simulada) OR EXISTS(SELECT 1 FROM ventas rv WHERE rv.caja_id=c.id AND NOT rv.es_simulada))
        GROUP BY c.id, u.nombre_completo
        ORDER BY c.hora_apertura DESC
      `, [fecha]);

      return successResponse(res, result);
    } catch (e) { next(e); }
  }
);

// GET /reportes/ventas/export-excel
router.get('/ventas/export-excel', authenticate, authorize('ADMINISTRADOR'),
  async (req: Request, res: Response, next: NextFunction) => {
    try {
      const desde = req.query.desde as string || new Date(new Date().setHours(0,0,0,0)).toISOString();
      const hasta = req.query.hasta as string || new Date().toISOString();

      const origen = parseOrigen(req.query.origen);
      const [report, detail] = [await loadSalesReport(desde,hasta,origen), await loadSalesDetail(desde,hasta,origen)];
      const workbook = salesReportExcel(report, detail);
      res.setHeader('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      res.setHeader('Content-Disposition', `attachment; filename=ventas-${new Date().toISOString().split('T')[0]}.xlsx`);
      await workbook.xlsx.write(res);
      res.end();
    } catch (e) { next(e); }
  }
);

router.get('/ventas/export-pdf', authenticate, authorize('ADMINISTRADOR'), async(req,res,next)=>{
  try {
    const desde=req.query.desde as string || new Date(new Date().setHours(0,0,0,0)).toISOString();
    const hasta=req.query.hasta as string || new Date().toISOString();
    const doc=salesReportPdf(await loadSalesReport(desde,hasta,parseOrigen(req.query.origen)));
    res.setHeader('Content-Type','application/pdf');
    res.setHeader('Content-Disposition','inline; filename=reporte-ventas.pdf');
    doc.pipe(res);doc.end();
  } catch(e) {next(e);}
});
export default router;
