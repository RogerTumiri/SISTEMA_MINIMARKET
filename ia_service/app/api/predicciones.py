from fastapi import APIRouter, Depends, HTTPException, BackgroundTasks, Request
from sqlalchemy.orm import Session
from sqlalchemy import text
from sqlalchemy.exc import OperationalError
from app.database.connection import get_db, SessionLocal
from app.services.forecasting_service import forecast_producto, business_today
from datetime import timedelta
from app.services.replenishment_service import replenishment_plan
import logging
import json
from threading import Lock

router = APIRouter()
logger = logging.getLogger(__name__)

HORIZONTES = [7, 14, 30]
_jobs = {}
_jobs_lock = Lock()


def _branch_key(scope):
    return (scope['empresa_id'], scope['sucursal_id'])


def get_all_productos(db: Session) -> list:
    """Obtiene todos los productos activos."""
    try:
        rows = db.execute(text("""
            SELECT p.id, p.nombre, p.proveedor_id, p.stock_actual, p.stock_minimo
            FROM productos p
            WHERE p.activo = true AND p.deleted_at IS NULL
        """)).fetchall()
        return [
            {
                "id": str(r[0]),
                "nombre": r[1],
                "proveedor_id": str(r[2]) if r[2] else None,
                "stock_actual": float(r[3]),
                "stock_minimo": float(r[4]) if r[4] is not None else None
            }
            for r in rows
        ]
    except OperationalError as e:
        logger.error(f"Error de conexión a DB: {e}")
        raise HTTPException(status_code=503, detail="Base de datos no disponible")


def guardar_prediccion(db: Session, producto_id: str, resultado: dict):
    """Guarda predicción en la base de datos."""
    if not resultado['predicciones']:
        db.execute(text("UPDATE predicciones_ia SET valido_hasta=:today WHERE producto_id=:pid AND evaluacion->>'version'='3' AND evaluacion->>'estado'='historial_insuficiente'"), {'today':business_today(),'pid':producto_id})
        db.commit()
        return
    for horizonte in HORIZONTES:
        pred_valor = resultado['predicciones'].get(f'{horizonte}_dias', 0)
        db.execute(text("""
            INSERT INTO predicciones_ia
                (producto_id, algoritmo, periodo_dias, unidades_predichas,
                 mae, mape, rmse, confianza, valido_hasta, evaluacion)
            VALUES
                (:pid, :alg, :dias, :pred, :mae, :mape, :rmse, :conf, :valid, CAST(:eval AS jsonb))
        """), {
            "pid":   producto_id,
            "alg":   resultado['algoritmo'],
            "dias":  horizonte,
            "pred":  pred_valor,
            "mae":   resultado['metricas']['mae'],
            "mape":  resultado['metricas']['mape'],
            "rmse":  resultado['metricas']['rmse'],
            "conf":  resultado['confianza'],
            "valid": business_today() + timedelta(days=1),
            "eval": json.dumps(resultado.get('evaluacion'), allow_nan=False),
        })
    db.commit()


def generar_sugerencias(db: Session, producto: dict, resultado: dict):
    """Refresh a pending purchase plan, without placing an order."""
    current = db.execute(text("SELECT stock_actual,stock_minimo FROM productos WHERE id=:pid FOR UPDATE"), {'pid': producto['id']}).fetchone()
    if current is None:
        return
    plan = replenishment_plan(current[0], current[1], resultado['predicciones'], resultado.get('evaluacion'))
    if not plan['cantidad_sugerida']:
        db.commit()
        return
    existing = db.execute(text("SELECT id,estado FROM sugerencias_recompra WHERE producto_id=:pid AND estado IN ('PENDIENTE','APROBADA') ORDER BY created_at DESC LIMIT 1"), {'pid': producto['id']}).fetchone()
    if existing and existing[1] == 'APROBADA':
        db.commit()
        return
    prediction = db.execute(text("SELECT id FROM predicciones_ia WHERE producto_id=:pid AND periodo_dias=30 ORDER BY fecha_prediccion DESC LIMIT 1"), {'pid': producto['id']}).fetchone()
    params = {'pid': producto['id'], 'prov': producto.get('proveedor_id'), 'cant': plan['cantidad_sugerida'],
              'prediction': prediction[0] if prediction else None, 'fecha': plan['fecha_agotamiento'] or business_today() + timedelta(days=30)}
    if existing:
        params['id'] = existing[0]
        db.execute(text("UPDATE sugerencias_recompra SET cantidad_sugerida=:cant,proveedor_id=:prov,prediccion_id=:prediction,fecha_limite_pedido=:fecha WHERE id=:id"), params)
    else:
        db.execute(text("INSERT INTO sugerencias_recompra(producto_id,proveedor_id,prediccion_id,cantidad_sugerida,fecha_limite_pedido) VALUES(:pid,:prov,:prediction,:cant,:fecha)"), params)
    db.commit()


def ejecutar_predicciones_bg(db: Session):
    """Tarea en background: ejecuta predicciones para todos los productos."""
    try:
        productos = get_all_productos(db)
    except HTTPException:
        logger.error("No se pudieron obtener productos (DB no disponible)")
        return {"exitosos": 0, "errores": 0, "error": "DB no disponible"}

    logger.info(f"Ejecutando predicciones para {len(productos)} productos...")

    exitosos = 0
    errores = 0
    for prod in productos:
        try:
            resultado = forecast_producto(db, prod['id'], HORIZONTES)
            guardar_prediccion(db, prod['id'], resultado)
            generar_sugerencias(db, prod, resultado)
            exitosos += 1
        except Exception as e:
            db.rollback()
            logger.error(f"Error predicción para {prod['nombre']}: {e}")
            errores += 1

    logger.info(f"Predicciones completadas: {exitosos} exitosas, {errores} errores")
    return {"exitosos": exitosos, "errores": errores}


def ejecutar_en_sesion_propia(scope: dict):
    # Background tasks outlive the request dependency. Use a separate scoped
    # session and FastAPI's thread pool so training does not block health/API.
    key = _branch_key(scope)
    try:
        with SessionLocal() as db:
            db.info['scope'] = dict(scope)
            result = ejecutar_predicciones_bg(db)
        with _jobs_lock:
            _jobs[key] = {'estado': 'error' if result.get('error') else 'terminado', **result}
        return result
    except Exception:
        logger.exception('No se completó la ejecución por sucursal')
        with _jobs_lock:
            _jobs[key] = {'estado': 'error'}


@router.get("/")
def listar_predicciones(db: Session = Depends(get_db)):
    """Lista las predicciones más recientes por producto."""
    try:
        rows = db.execute(text("""
            SELECT DISTINCT ON (pia.producto_id, pia.periodo_dias)
                pia.id, pia.producto_id, p.nombre as nombre_producto,
                pia.algoritmo, pia.periodo_dias, pia.unidades_predichas,
                pia.mae, pia.mape, pia.rmse, pia.confianza,
                pia.fecha_prediccion, pia.valido_hasta, pia.evaluacion, p.stock_actual, p.stock_minimo, p.imagen_url,
                p.codigo_barras,p.precio_compra,p.precio_referencia_fecha,p.stock_requiere_conteo
            FROM predicciones_ia pia
            JOIN productos p ON p.id = pia.producto_id
            WHERE pia.valido_hasta > (CURRENT_TIMESTAMP AT TIME ZONE 'America/La_Paz')::date
              AND p.activo = true AND p.deleted_at IS NULL
            ORDER BY pia.producto_id, pia.periodo_dias, pia.fecha_prediccion DESC
            LIMIT 3000
        """)).fetchall()
    except OperationalError:
        raise HTTPException(status_code=503, detail="Base de datos no disponible")

    # Agrupar por producto
    productos_map: dict = {}
    for r in rows:
        pid = str(r[1])
        if pid not in productos_map:
            productos_map[pid] = {
                "producto_id":      pid,
                "nombre_producto":  r[2],
                "algoritmo":        r[3],
                "predicciones":     {},
                "metricas":         {k: float(v) if v is not None else None for k, v in zip(('mae', 'mape', 'rmse'), r[6:9])},
                "confianza":        None,
                "evaluacion":       r[12] or {'estado': 'sin_validacion'},
                "valido_hasta":     str(r[11]),
                "stock_actual": None if r[19] else float(r[13]), "stock_minimo": float(r[14]) if r[14] is not None else None, "imagen_url": r[15],
                "codigo": r[16], "costo_referencia": float(r[17]) if r[17] is not None else None,
                "fecha_precio_referencia": str(r[18]) if r[18] else None,
            }
        productos_map[pid]["predicciones"][f"{r[4]}_dias"] = float(r[5])

    for product in productos_map.values():
        product['reposicion'] = replenishment_plan(product['stock_actual'], product['stock_minimo'], product['predicciones'], product['evaluacion'])

    with _jobs_lock:
        job = dict(_jobs.get(_branch_key(db.info['scope']), {'estado': 'inactivo'}))
    return {"success": True, "data": list(productos_map.values()), "ejecucion": job}


@router.post("/ejecutar")
async def ejecutar_manual(
    background_tasks: BackgroundTasks,
    request: Request,
):
    """Ejecuta el re-entrenamiento de modelos manualmente."""
    scope = dict(request.state.scope)
    with _jobs_lock:
        key = _branch_key(scope)
        if _jobs.get(key, {}).get('estado') == 'calculando':
            return {'success': True, 'message': 'Ya existe un cálculo en curso para esta sucursal.'}
        _jobs[key] = {'estado': 'calculando'}
    background_tasks.add_task(ejecutar_en_sesion_propia, scope)
    return {
        "success": True,
        "message": "Predicciones ejecutándose en background. Resultados disponibles en minutos.",
    }


@router.get("/producto/{producto_id}")
def prediccion_producto(producto_id: str, demo: bool = False, db: Session = Depends(get_db)):
    """Predicción en tiempo real. Usa solo ventas reales; demo=true incluye las
    ventas simuladas para demostración y nunca se guarda."""
    try:
        resultado = forecast_producto(db, producto_id, HORIZONTES, incluir_simuladas=demo)
        return {"success": True, "data": resultado}
    except LookupError:
        raise HTTPException(status_code=404, detail="Producto no disponible en esta sucursal")
    except Exception as e:
        logger.error(f"Error en predicción para {producto_id}: {e}")
        raise HTTPException(status_code=503, detail="No se pudo calcular la predicción")
