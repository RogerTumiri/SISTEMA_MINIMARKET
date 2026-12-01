from unittest.mock import Mock
import pytest
from pydantic import ValidationError
from fastapi import HTTPException
from app.services.replenishment_service import replenishment_plan
from app.api.sugerencias import AprobarBody, aprobar_sugerencia


def test_whole_item_purchase_amount_and_stock_coverage():
    result = replenishment_plan(20, 5, {'30_dias': 60.1}, {'pronostico_diario': [{'cantidad': 2}] * 30})
    assert result['cantidad_sugerida'] == 46
    assert result['stock_objetivo'] == 66
    assert result['dias_cobertura'] == 10
    assert result['prioridad'] == 'planificar'


def test_sufficient_stock_and_zero_forecast_do_not_invent_urgency():
    assert replenishment_plan(100, 5, {'30_dias': 60})['cantidad_sugerida'] == 0
    result = replenishment_plan(50, 5, {'30_dias': 0})
    assert result['dias_cobertura'] is None and result['prioridad'] == 'suficiente'
    assert replenishment_plan(0, 5, {'30_dias': 0})['cantidad_sugerida'] == 10


def test_fractional_order_is_rejected():
    with pytest.raises(ValidationError):
        AprobarBody(cantidad_aprobada=3.5)


@pytest.mark.asyncio
async def test_stock_change_blocks_stale_approval_and_rolls_back():
    db = Mock()
    db.execute.return_value.fetchone.return_value = (100, 5, 50, {})
    with pytest.raises(HTTPException) as error:
        await aprobar_sugerencia('id', AprobarBody(cantidad_aprobada=30), db)
    assert error.value.status_code == 409
    assert db.execute.call_count == 1
    db.rollback.assert_called_once()
    db.commit.assert_not_called()


def _validated(days_ago, **extra):
    from datetime import timedelta
    from app.services.forecasting_service import business_today
    return {'version': 3, 'estado': 'validacion_temporal', 'ultimo_dia': str(business_today() - timedelta(days=days_ago)),
            'origen': {'stock_requiere_conteo': False}, 'pronostico_diario': [{'cantidad': 2}] * 30, **extra}


def test_validated_recent_forecast_with_counted_stock_suggests_purchase():
    result = replenishment_plan(10, 8, {'30_dias': 60}, _validated(1))
    assert result['prioridad'] == 'urgente' and result['cantidad_sugerida'] == 58 and result['dias_cobertura'] == 5


@pytest.mark.parametrize('evaluation', [
    _validated(1, origen={'stock_requiere_conteo': True}),
    _validated(1, estado='historial_insuficiente'),
    _validated(40),
])
def test_uncounted_unvalidated_or_stale_forecast_requires_review(evaluation):
    result = replenishment_plan(10, 8, {'30_dias': 60}, evaluation)
    assert result['prioridad'] == 'requiere_revision' and result['cantidad_sugerida'] == 0
