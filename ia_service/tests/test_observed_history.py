import pytest
from datetime import date
import numpy as np
import pandas as pd
from app.services.observed_history import forecast_observed
from app.services import forecasting_service as engines
from app.services.replenishment_service import replenishment_plan

def frame(dates, values):
    f=pd.DataFrame({'ds':pd.to_datetime(dates),'y':values})
    f.attrs['origen']={'tipo':'real','ventas_simuladas':0,'stock_requiere_conteo':True}
    return f

def test_unknown_days_are_not_zero_and_future_starts_today():
    f=frame(['2026-11-01','2026-11-03'],[3,5])
    r=forecast_observed(f,[7],date(2026,11,16))
    assert r['evaluacion']['dias_desconocidos']==1
    assert r['evaluacion']['dias_observados']==2
    assert r['evaluacion']['corte_desactualizado']
    assert r['evaluacion']['pronostico_diario']==[]
    assert r['predicciones']=={}
    assert r['evaluacion']['estado']=='historial_insuficiente'
    assert r['metricas']['mae'] is None

def test_chronological_observed_validation(monkeypatch):
    monkeypatch.setattr(engines,'PROPHET_AVAILABLE',False)
    monkeypatch.setattr(engines,'STATSMODELS_AVAILABLE',False)
    dates=pd.date_range('2026-07-01',periods=100)
    f=frame(dates,[2]*70+[10]*30)
    f=f.drop([75,80,85])
    r=forecast_observed(f,[7,14,30],date(2026,11,16))
    e=r['evaluacion'];assert e['dias_validacion']==27
    assert e['dias_entrenamiento_observados']==70
    assert e['candidatos']['Naive']['mae']==8
    assert all(x['real']==10 for x in e['validacion_diaria'])
    assert e['wape']==80
    assert e['horizontes_validados']==[]
    assert all(np.isfinite(x) for x in r['predicciones'].values())

def test_unknown_inventory_never_produces_purchase_quantity():
    p=replenishment_plan(0,None,{'30_dias':100},{'version':3,'origen':{'stock_requiere_conteo':True}})
    assert p['stock_actual'] is None and p['stock_objetivo'] is None
    assert p['cantidad_sugerida']==0 and p['prioridad']=='requiere_revision'


# --- Calendario de la tienda y demanda esporádica -----------------------------
from unittest.mock import Mock
from app.services.observed_history import _croston, _tsb, load_store_days


def sporadic(days=120, every=10, qty=1):
    dates = pd.date_range('2026-07-01', periods=days)
    sold = [d for i, d in enumerate(dates) if i % every == 0]
    return dates, frame(sold, [qty] * len(sold))


def test_store_days_without_product_sale_count_as_zero(monkeypatch):
    monkeypatch.setattr(engines, 'PROPHET_AVAILABLE', False)
    monkeypatch.setattr(engines, 'STATSMODELS_AVAILABLE', False)
    store, f = sporadic()
    r = forecast_observed(f, [7, 14, 30], store[-1].date() + pd.Timedelta(days=1), list(store))
    e = r['evaluacion']
    assert e['calendario'] == 'dias_tienda' and e['dias_desconocidos'] == 0
    assert e['dias_con_ventas'] == 12 and e['dias_observados'] == 120
    # 1 unidad cada 10 días ≈ 3 en 30 días; antes se estimaba 1 por día (30).
    assert 1.5 <= r['predicciones']['30_dias'] <= 4.5
    assert e['ventanas_validacion'] == 3 and e['estado'] == 'validacion_temporal'


def test_days_without_any_store_record_stay_unknown(monkeypatch):
    monkeypatch.setattr(engines, 'PROPHET_AVAILABLE', False)
    monkeypatch.setattr(engines, 'STATSMODELS_AVAILABLE', False)
    store, f = sporadic()
    closed = store[40:50]
    r = forecast_observed(f, [30], store[-1].date(), [d for d in store if d not in closed])
    e = r['evaluacion']
    assert e['dias_desconocidos'] == 10 - 1  # el día 40 tuvo venta del producto: es conocido
    assert all(row['observado'] for row in e['historial_diario'])


def test_selection_does_not_reward_zero_forecasts_for_sporadic_sales(monkeypatch):
    monkeypatch.setattr(engines, 'PROPHET_AVAILABLE', False)
    monkeypatch.setattr(engines, 'STATSMODELS_AVAILABLE', False)
    store, f = sporadic(days=150, every=3, qty=2)
    r = forecast_observed(f, [30], store[-1].date(), list(store))
    # Media real: 2 unidades cada 3 días = 20 en 30 días.
    assert 12 <= r['predicciones']['30_dias'] <= 28
    for name, measures in r['evaluacion']['candidatos'].items():
        assert 'puntaje' in measures and 'sesgo' in measures, name


def test_combined_model_only_wins_when_it_validates_better(monkeypatch):
    monkeypatch.setattr(engines, 'PROPHET_AVAILABLE', False)
    monkeypatch.setattr(engines, 'STATSMODELS_AVAILABLE', False)
    store, f = sporadic(days=150, every=2, qty=3)
    r = forecast_observed(f, [30], store[-1].date(), list(store))
    candidates = r['evaluacion']['candidatos']
    best = min(v['puntaje'] for v in candidates.values())
    assert candidates[r['algoritmo']]['puntaje'] == best
    assert candidates['Combinado']['componentes'][0] != candidates['Combinado']['componentes'][1]


def test_intermittent_estimators():
    values = np.array([0, 0, 4, 0, 0, 0, 4, 0, 0, 0, 4], float)
    assert _croston(values, sba=False) == pytest.approx(1.0, rel=.3)
    assert _croston(values) < _croston(values, sba=False)
    assert _croston(np.zeros(10)) == 0 and _tsb(np.zeros(10)) == 0
    # TSB baja cuando el producto deja de venderse; Croston no.
    stopped = np.r_[values, np.zeros(60)]
    assert _tsb(stopped) < _tsb(values) / 2
    assert _croston(stopped) == _croston(values)


def test_store_days_query_is_limited_to_the_window():
    db = Mock()
    db.execute.return_value.fetchall.return_value = [(date(2026, 11, 1),), (date(2026, 11, 2),)]
    days = load_store_days(db, date(2026, 11, 16))
    sql, params = db.execute.call_args.args
    assert 'ventas_analiticas' in str(sql) and 'DISTINCT fecha' in str(sql)
    assert params == {'start': date(2025, 11, 16), 'today': date(2026, 11, 16)}
    assert days == [pd.Timestamp('2026-11-01'), pd.Timestamp('2026-11-02')]
