from sqlalchemy import create_engine, event, text
from sqlalchemy.orm import DeclarativeBase, sessionmaker, Session
from fastapi import Request
import os
from pathlib import Path
from dotenv import load_dotenv

# Cargar .env desde la carpeta del ia_service
_env_path = Path(__file__).parent.parent.parent / '.env'
load_dotenv(dotenv_path=_env_path)

# También intentar desde directorio de trabajo
load_dotenv()

DATABASE_URL = os.getenv(
    "DATABASE_URL",
    "postgresql://minimarket_runtime@localhost:5432/minimarket_db"
)


def get_engine():
    """Crea el engine de SQLAlchemy con manejo de errores."""
    try:
        engine = create_engine(
            DATABASE_URL,
            pool_size=5,
            max_overflow=10,
            pool_pre_ping=True,     # Verifica conexiones antes de usarlas
            pool_recycle=3600,      # Recicla conexiones cada hora
            connect_args={"connect_timeout": 5},
        )
        return engine
    except Exception as e:
        import logging
        logging.getLogger(__name__).error(f"Error creando engine de DB: {e}")
        raise


engine = get_engine()
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)


class Base(DeclarativeBase):
    pass


@event.listens_for(Session, 'after_begin')
def apply_scope(session, transaction, connection):
    scope = session.info.get('scope')
    if not scope:
        raise RuntimeError('La conexión IA necesita empresa, sucursal y responsable')
    for key, value in scope.items():
        connection.execute(text('SELECT set_config(:key,:value,true)'), {'key': 'app.' + key, 'value': value})


def get_db(request: Request):
    """Dependency que provee una sesión de DB y la cierra al terminar."""
    db = SessionLocal()
    db.info['scope'] = request.state.scope
    try:
        yield db
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()
