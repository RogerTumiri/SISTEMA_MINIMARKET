"""Exercise the installed forecasting engines, including their native runtime."""
import math

import pandas as pd
import pytest
import numpy as np
from unittest.mock import Mock
from datetime import date
from app.services import forecasting_service as service

from app.services.forecasting_service import (
    arima_forecast,
    moving_average_forecast,
    prophet_forecast,
)


@pytest.mark.parametrize("predict", [prophet_forecast, arima_forecast, moving_average_forecast])
def test_forecasting_runtime(predict):
    history = pd.DataFrame({
        "ds": pd.date_range("2026-01-01", periods=30),
        "y": [8 + (day % 7) for day in range(30)],
    })
    result = predict(history, [7, 14, 30])
    assert set(result["predicciones"]) == {"7_dias", "14_dias", "30_dias"}
    assert all(math.isfinite(value) and value >= 0 for value in result["predicciones"].values())
    assert all(value is None for value in result["metricas"].values())
    assert result['confianza'] is None


@pytest.mark.parametrize("predict", [prophet_forecast, arima_forecast])
def test_forecasting_with_days_without_sales(predict):
    history = pd.DataFrame({
        "ds": pd.date_range("2026-01-01", periods=35),
        "y": [0, 0, 0, 3, 0, 0, 8] * 5,
    })
    result = predict(history, [7, 14, 30])
    assert result['metricas']['mape'] is None
    assert result['confianza'] is None
    assert all(math.isfinite(value) and value >= 0 for value in result["predicciones"].values())


def history(values):
    return pd.DataFrame({'ds': pd.date_range('2026-01-01', periods=len(values)), 'y': values})


def test_prophet_sums_first_future_days_and_clips_each_day(monkeypatch):
    class FakeProphet:
        def __init__(self, **kwargs): pass
        def fit(self, df): pass
        def make_future_dataframe(self, periods, include_history):
            assert include_history is False
            return pd.DataFrame({'ds': pd.date_range('2026-02-01', periods=periods)})
        def predict(self, future):
            return pd.DataFrame({'yhat': [-100, 2, 3, 4, 5, 6, 7] + list(range(8, 31))})
    monkeypatch.setattr(service, 'Prophet', FakeProphet)
    monkeypatch.setattr(service, 'PROPHET_AVAILABLE', True)
    result = prophet_forecast(history([2] * 30), [7, 14, 30])['predicciones']
    assert result == {'7_dias': 27.0, '14_dias': 104.0, '30_dias': 464.0}


def test_missing_dates_include_trailing_zero_sales_and_aggregate_duplicates():
    data = pd.DataFrame({'ds': ['2026-01-02', '2026-01-02', '2026-01-04'], 'y': [2, 3, 1]})
    result = service.fill_missing_dates(data, '2026-01-01', '2026-01-07')
    assert result['y'].tolist() == [0, 5, 0, 1, 0, 0, 0]


@pytest.mark.parametrize('values', [[], [3], [0]*50, [1]*14])
def test_short_or_no_sales_does_not_claim_precision(values):
    result = service.forecast_series(history(values))
    assert result['evaluacion']['estado'] == 'historial_insuficiente'
    assert result['confianza'] is None
    assert all(value is None for value in result['metricas'].values())
    assert result['predicciones']['7_dias'] == (21 if values == [3] else (7 if values == [1]*14 else 0))


def test_chronological_split_never_trains_on_validation_dates(monkeypatch):
    seen = []
    def predict(name, frame, steps):
        seen.append((name, len(frame), steps, frame['ds'].max()))
        return np.full(steps, frame['y'].iloc[-1])
    monkeypatch.setattr(service, '_daily_forecast', predict)
    result = service.forecast_series(history([1]*60 + [10]*30))
    evaluations = seen[:-1]
    assert all(length == 60 and steps == 30 for _, length, steps, _ in evaluations)
    assert seen[-1][1] == 90  # Refit only after choosing the model.
    assert result['metricas']['mae'] == 9
    assert result['evaluacion']['horizontes_validados'] == [7, 14, 30]


def test_weekly_benchmark_can_win_against_complex_models(monkeypatch):
    monkeypatch.setattr(service, 'PROPHET_AVAILABLE', False)
    monkeypatch.setattr(service, 'STATSMODELS_AVAILABLE', False)
    result = service.forecast_series(history([1, 1, 2, 2, 4, 9, 15]*12))
    assert result['algoritmo'] == 'EstacionalSemanal'
    assert result['metricas']['mae'] == 0
    assert result['predicciones']['7_dias'] == 34


def test_failed_complex_engine_uses_validated_benchmark(monkeypatch):
    original = service._daily_forecast
    def predict(name, df, steps):
        if name in ['Prophet', 'ARIMA']:
            raise RuntimeError('native engine failure')
        return original(name, df, steps)
    monkeypatch.setattr(service, '_daily_forecast', predict)
    result = service.forecast_series(history([2]*60))
    assert result['algoritmo'] == 'MediaMovil'
    assert result['evaluacion']['estado'] == 'validacion_temporal'
    assert result['metricas']['mae'] == 0


@pytest.mark.parametrize('values', [[-1], [float('nan')], [float('inf')]])
def test_invalid_history_is_not_a_zero_forecast(values):
    with pytest.raises(ValueError):
        service.forecast_series(history(values))


def test_database_failure_is_not_treated_as_no_sales():
    db = Mock()
    db.execute.side_effect = RuntimeError('database unavailable')
    with pytest.raises(RuntimeError):
        service.forecast_producto(db, 'product')


def test_query_uses_local_complete_days_and_product_creation(monkeypatch):
    monkeypatch.setattr(service, 'business_today', lambda: date(2026, 1, 8))
    db = Mock()
    db.execute.return_value.fetchone.return_value = (date(2026, 1, 2), 'und')
    db.execute.return_value.fetchall.return_value = [(date(2026, 1, 3), 5, 0, 1)]
    result = service.get_ventas_producto(db, 'product')
    assert result['y'].tolist() == [0, 5, 0, 0, 0, 0]
    sql, params = db.execute.call_args.args
    assert 'America/La_Paz' in str(sql) and "v.estado = 'COMPLETADA'" in str(sql)
    assert params['today'] == date(2026, 1, 8)
    assert params['start'] == date(2026, 1, 2)
    assert result.attrs['origen'] == {'tipo': 'real', 'ventas_simuladas': 0, 'ventas_reales': 1, 'simuladas_excluidas': 0, 'unidad': 'und'}
    # La serie real nunca suma ventas simuladas ni anuladas.
    assert 'NOT v.es_simulada' in str(sql) and params['demo'] is False


def test_imported_history_keeps_origin_and_unknown_days(monkeypatch):
    monkeypatch.setattr(service, 'business_today', lambda: date(2026, 11, 4))
    db = Mock()
    db.execute.return_value.fetchone.return_value = ('L', True, None)
    db.execute.return_value.fetchall.return_value = [(date(2026, 9, 1), 5, 1, 0), (date(2026, 11, 3), 8, 1, 1)]
    result = service.forecast_producto(db, 'product')
    evaluation = result['evaluacion']
    assert evaluation['dias_historial'] == 64
    assert evaluation['dias_observados'] == 2
    assert evaluation['dias_desconocidos'] == 62
    assert evaluation['origen']['ventas_simuladas'] == 0
    assert evaluation['origen']['lineas_importadas'] == 2
    assert result['predicciones'] == {}
    assert 'ventas_analiticas' in str(db.execute.call_args.args[0])


def test_chart_forecasts_reconcile_with_horizon_totals(monkeypatch):
    monkeypatch.setattr(service, 'PROPHET_AVAILABLE', False)
    monkeypatch.setattr(service, 'STATSMODELS_AVAILABLE', False)
    result = service.forecast_series(history([1, 1, 2, 2, 4, 9, 15] * 10))
    evaluation = result['evaluacion']
    assert len(evaluation['validacion_diaria']) == 30
    assert evaluation['validacion_diaria'][0]['fecha'] == evaluation['inicio_validacion']
    for days in (7, 14, 30):
        assert sum(row['cantidad'] for row in evaluation['pronostico_diario'][:days]) == pytest.approx(result['predicciones'][f'{days}_dias'], abs=.01)


def test_unit_forecasts_are_whole_and_do_not_round_up_every_day(monkeypatch):
    frame = history([3] * 65)
    frame.attrs['origen'] = {'unidad': 'und', 'ventas_simuladas': 0, 'ventas_reales': 65, 'tipo': 'real'}
    monkeypatch.setattr(service, 'get_ventas_producto', lambda *args, **kwargs: frame)
    monkeypatch.setattr(service, '_daily_forecast', lambda name, df, steps: np.full(steps, 3.2))
    result = service.forecast_producto(Mock(), 'product', incluir_simuladas=True)
    daily = result['evaluacion']['pronostico_diario']
    assert all(type(row['cantidad']) is int for row in daily)
    assert result['predicciones'] == {'7_dias': 23, '14_dias': 45, '30_dias': 96}
    assert result['metricas']['mae'] == .2
    assert sum(row['cantidad'] for row in daily) == 96


def test_foreign_or_deleted_product_is_rejected():
    db = Mock()
    db.execute.return_value.fetchone.return_value = None
    with pytest.raises(LookupError):
        service.forecast_producto(db, 'foreign-product')


def test_zero_sales_metrics_are_defined_without_invented_percentages():
    metrics = service.error_metrics([0, 0], [1, 2])
    assert metrics['mae'] == 1.5
    assert metrics['mape'] is None and metrics['wape'] is None


@pytest.mark.parametrize('values', [
    [1, 1, 2, 2, 4, 9, 15]*12,
    [2 + day*.2 for day in range(90)],
    [0, 0, 0, 3, 0, 0, 8]*12,
])
def test_installed_engines_select_no_worse_than_moving_average(values):
    result = service.forecast_series(history(values))
    evaluation = result['evaluacion']
    assert evaluation['estado'] == 'validacion_temporal'
    assert evaluation['dias_validacion'] == 30
    assert result['metricas']['mae'] <= evaluation['candidatos']['MediaMovil']['mae']
    totals = [result['predicciones'][key] for key in ['7_dias', '14_dias', '30_dias']]
    assert all(math.isfinite(v) and v >= 0 for v in totals)
    assert totals == sorted(totals)


def test_demo_mode_is_explicit_and_labels_simulated_history(monkeypatch):
    monkeypatch.setattr(service, 'business_today', lambda: date(2026, 11, 4))
    db = Mock()
    db.execute.return_value.fetchone.return_value = (date(2026, 9, 1), 'und')
    db.execute.return_value.fetchall.return_value = [(date(2026, 9, 1), 5, 1, 0), (date(2026, 11, 3), 8, 1, 1)]
    real = service.get_ventas_producto(db, 'product')
    assert db.execute.call_args.args[1]['demo'] is False
    assert real.attrs['origen']['tipo'] == 'real' and real.attrs['origen']['simuladas_excluidas'] == 2
    demo = service.get_ventas_producto(db, 'product', incluir_simuladas=True)
    assert db.execute.call_args.args[1]['demo'] is True
    assert demo.attrs['origen'] == {'tipo': 'mixto', 'ventas_simuladas': 2, 'ventas_reales': 1, 'simuladas_excluidas': 0, 'unidad': 'und'}
