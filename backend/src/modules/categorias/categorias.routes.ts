import { Router } from 'express';
import { authenticate } from '@shared/middleware/authenticate.middleware';
import { authorize } from '@shared/middleware/authorize.middleware';
import { AppDataSource } from '@database/data-source';
import { Categoria } from '@database/entities/categoria.entity';
import { successResponse, AppError } from '@shared/utils/AppError';
import Joi from 'joi';
import { Request, Response, NextFunction } from 'express';

// Las categorías de Productos son la única fuente de los filtros de Vender:
// no hay listas de categorías en el código de la app.
const router = Router();
const repo   = AppDataSource.getRepository(Categoria);

const schema = Joi.object({
  nombre:      Joi.string().trim().min(1).max(100).required(),
  descripcion: Joi.string().trim().max(500).allow('', null).optional(),
  parent_id:   Joi.number().integer().allow(null).optional(),
  icono:       Joi.string().max(100).allow('', null).optional(),
  color_hex:   Joi.string().pattern(/^#[0-9a-fA-F]{6}$/).allow(null).optional(),
  activo:      Joi.boolean().default(true),
});

async function assertUniqueName(nombre: string, excludeId?: number) {
  const [found] = await AppDataSource.query(`SELECT id,activo FROM categorias
    WHERE normalize_product_name(nombre)=normalize_product_name($1) AND ($2::int IS NULL OR id<>$2) LIMIT 1`, [nombre, excludeId ?? null]);
  if (found) throw new AppError('CATEGORIA_DUPLICADA',
    found.activo ? 'Ya existe una categoría con ese nombre' : 'Ya existe una categoría inactiva con ese nombre; reactívala en lugar de duplicarla', 409, found, 'nombre');
}

// GET /categorias            → activas (filtros de Vender y formularios)
// GET /categorias?todas=true → incluye inactivas (administración)
router.get('/', authenticate, async (req: Request, res: Response, next: NextFunction) => {
  try {
    const all = req.query.todas === 'true';
    const cats = await AppDataSource.query(`SELECT c.id,c.nombre,c.descripcion,c.parent_id,c.icono,c.color_hex,c.activo,
        (SELECT count(*)::int FROM productos p WHERE p.categoria_id=c.id AND p.deleted_at IS NULL AND p.activo) AS productos
      FROM categorias c WHERE ($1::boolean OR c.activo) ORDER BY normalize_product_name(c.nombre)`, [all]);
    return successResponse(res, cats);
  } catch (e) { next(e); }
});

router.post('/', authenticate, authorize('ADMINISTRADOR'), async (req: Request, res: Response, next: NextFunction) => {
  try {
    const { error, value } = schema.validate(req.body);
    if (error) throw new AppError('VALIDACION', error.message, 400);
    await assertUniqueName(value.nombre);
    const cat = await repo.save(repo.create(value));
    return successResponse(res, cat, 'Categoría creada', 201);
  } catch (e) { next(e); }
});

router.put('/:id', authenticate, authorize('ADMINISTRADOR'), async (req: Request, res: Response, next: NextFunction) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id) || id <= 0) throw new AppError('VALIDACION', 'Categoría no válida', 400);
    const { error, value } = schema.fork(['nombre'], s => s.optional()).validate(req.body, { noDefaults: true });
    if (error) throw new AppError('VALIDACION', error.message, 400);
    const current = await repo.findOne({ where: { id } });
    if (!current) throw new AppError('NO_ENCONTRADO', 'Categoría no encontrada', 404);
    if (value.nombre !== undefined) await assertUniqueName(value.nombre, id);
    await repo.update(id, { ...value, updated_at: new Date() });
    return successResponse(res, await repo.findOne({ where: { id } }), 'Categoría actualizada');
  } catch (e) { next(e); }
});

// Desactivar no borra: los productos conservan su historial y siguen visibles
// en "Todos" y en la búsqueda de Vender.
router.delete('/:id', authenticate, authorize('ADMINISTRADOR'), async (req: Request, res: Response, next: NextFunction) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id) || id <= 0) throw new AppError('VALIDACION', 'Categoría no válida', 400);
    const result = await repo.update(id, { activo: false, updated_at: new Date() } as any);
    if (!result.affected) throw new AppError('NO_ENCONTRADO', 'Categoría no encontrada', 404);
    return successResponse(res, null, 'Categoría desactivada');
  } catch (e) { next(e); }
});

export default router;
