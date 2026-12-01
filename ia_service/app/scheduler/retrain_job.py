from apscheduler.schedulers.background import BackgroundScheduler
from apscheduler.triggers.cron import CronTrigger
import logging
import os
from uuid import UUID, uuid4

logger = logging.getLogger(__name__)

CRON = os.getenv("MODEL_RETRAIN_CRON", "0 2 * * mon")  # Lunes 2AM


def retrain_all_models():
    """Cron job: re-entrena modelos para todos los productos activos."""
    logger.info("⏰ Iniciando re-entrenamiento semanal de modelos IA...")

    try:
        from app.database.connection import SessionLocal
        from app.api.predicciones import ejecutar_predicciones_bg
    except Exception as e:
        logger.error(f"No se pudieron importar dependencias: {e}")
        return

    db = SessionLocal()
    try:
        # A scheduled run has an explicit service actor and branch.
        db.info['scope'] = {
            'empresa_id': str(UUID(os.environ['IA_EMPRESA_ID'])),
            'sucursal_id': str(UUID(os.environ['IA_SUCURSAL_ID'])),
            'usuario_id': str(UUID(os.environ['IA_USUARIO_ID'])),
            'solicitud_id': str(uuid4()),
        }
        ejecutar_predicciones_bg(db)
    except Exception as e:
        logger.error(f"Error general en re-entrenamiento: {e}")
    finally:
        db.close()


def setup_scheduler() -> BackgroundScheduler:
    """Configura el scheduler con el cron definido en env."""
    try:
        scheduler = BackgroundScheduler(timezone="America/La_Paz")
    except Exception:
        # Si la zona horaria no es válida, usar UTC
        scheduler = BackgroundScheduler(timezone="UTC")

    # Parsear cron: "0 2 * * mon" → minute hour day month day_of_week
    cron_parts = CRON.split()
    if len(cron_parts) == 5:
        minute, hour, day, month, day_of_week = cron_parts
        trigger = CronTrigger(
            minute=minute, hour=hour, day=day,
            month=month, day_of_week=day_of_week, timezone="America/La_Paz",
        )
    else:
        # Default: Lunes 2 AM
        trigger = CronTrigger(day_of_week="mon", hour=2, minute=0, timezone="America/La_Paz")

    scheduler.add_job(
        retrain_all_models,
        trigger=trigger,
        id="retrain_models",
        name="Reentrenamiento semanal de modelos IA",
        replace_existing=True,
        misfire_grace_time=3600,
    )
    return scheduler
