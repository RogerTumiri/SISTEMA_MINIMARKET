"""Daily sales forecasts with chronological validation and simple benchmarks.

Observed sales are not unconstrained demand: stockouts, promotions and lost
sales are not modeled. Never interpret forecast errors as confidence.
"""
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo
import logging

import numpy as np
import pandas as pd
from sqlalchemy import text
from sqlalchemy.orm import Session

logger = logging.getLogger(__name__)
try:
    from prophet import Prophet
    PROPHET_AVAILABLE = True
except ImportError:
    PROPHET_AVAILABLE = False
try:
    from statsmodels.tsa.arima.model import ARIMA
    from statsmodels.tsa.holtwinters import ExponentialSmoothing
    STATSMODELS_AVAILABLE = True
except ImportError:
    STATSMODELS_AVAILABLE = False


def business_today():
    return datetime.now(ZoneInfo('America/La_Paz')).date()


def fill_missing_dates(df, start=None, end=None):
    """Aggregate duplicate dates and include zero-sales days at both ends."""
    if df.empty and (start is None or end is None):
        return pd.DataFrame(columns=['ds', 'y'])
    data = df.copy()
    data['ds'] = pd.to_datetime(data['ds']).dt.normalize()
    data['y'] = pd.to_numeric(data['y'], errors='raise').astype(float)
    if not np.isfinite(data['y']).all() or (data['y'] < 0).any():
        raise ValueError('El historial contiene cantidades inválidas')
    start = pd.Timestamp(start if start is not None else data['ds'].min())
    end = pd.Timestamp(end if end is not None else data['ds'].max())
    series = data.groupby('ds')['y'].sum()
    return series.reindex(pd.date_range(start, end), fill_value=0).rename_axis('ds').reset_index()


def get_ventas_producto(db: Session, producto_id: str, dias: int = 365, incluir_simuladas: bool = False):
    """Serie diaria en unidades base del producto (cada tamaño es un producto).

    La serie real excluye siempre ventas anuladas y ventas simuladas. Las
    simuladas solo entran con incluir_simuladas=True (modo demostración), que
    nunca se guarda como predicción real.
    """
    # Runtime role and session scope enforce company/branch RLS.
    # A database failure must not become a zero forecast.
    product = db.execute(text("""
        SELECT LEAST((p.created_at AT TIME ZONE 'America/La_Paz')::date,
                     (SELECT MIN((v.created_at AT TIME ZONE 'America/La_Paz')::date)
                      FROM venta_items vi JOIN ventas v ON v.id=vi.venta_id
                      WHERE vi.producto_id=p.id AND v.estado='COMPLETADA'
                        AND (:demo OR NOT v.es_simulada))),
               u.simbolo
        FROM productos p JOIN unidades_medida u ON u.id=p.unidad_medida_id
        WHERE p.id = :pid AND p.activo = true AND p.deleted_at IS NULL
    """), {'pid': producto_id, 'demo': incluir_simuladas}).fetchone()
    if product is None:
        raise LookupError('Producto no disponible en esta sucursal')
    today = business_today()
    start = max(product[0], today - timedelta(days=dias))
    end = today - timedelta(days=1)
    # vi.cantidad está siempre en unidades base: un paquete vendido ya se
    # registró como sus unidades equivalentes.
    rows = db.execute(text("""
        SELECT (v.created_at AT TIME ZONE 'America/La_Paz')::date AS ds,
               COALESCE(SUM(vi.cantidad) FILTER (WHERE :demo OR NOT v.es_simulada), 0) AS y,
               COUNT(DISTINCT v.id) FILTER (WHERE v.es_simulada) AS simuladas,
               COUNT(DISTINCT v.id) FILTER (WHERE NOT v.es_simulada) AS reales
        FROM venta_items vi JOIN ventas v ON v.id = vi.venta_id
        WHERE vi.producto_id = :pid AND v.estado = 'COMPLETADA'
          AND v.created_at >= (CAST(:start AS date)::timestamp AT TIME ZONE 'America/La_Paz')
          AND v.created_at < (CAST(:today AS date)::timestamp AT TIME ZONE 'America/La_Paz')
        GROUP BY 1 ORDER BY 1
    """), {'pid': producto_id, 'start': start, 'today': today, 'demo': incluir_simuladas}).fetchall()
    data = pd.DataFrame(rows, columns=['ds', 'y', 'simuladas', 'reales'])
    result = fill_missing_dates(data[['ds', 'y']], start, end)
    simulated, real = int(data['simuladas'].sum()), int(data['reales'].sum())
    used = simulated if incluir_simuladas else 0
    result.attrs['origen'] = {
        'tipo': 'mixto' if used and real else 'simulado' if used else 'real',
        'ventas_simuladas': used, 'ventas_reales': real,
        'simuladas_excluidas': 0 if incluir_simuladas else simulated,
        'unidad': product[1],
    }
    return result


def demand_mape(y_true, y_pred):
    """MAPE over strictly positive observations; undefined for all zero."""
    actual, predicted = np.asarray(y_true, float), np.asarray(y_pred, float)
    positive = actual > 0
    if not positive.any():
        return None
    return float(np.mean(np.abs(actual[positive] - predicted[positive]) / actual[positive]) * 100)


def error_metrics(actual, predicted):
    actual, predicted = np.asarray(actual, float), np.asarray(predicted, float)
    error = actual - predicted
    return {
        'mae': float(np.abs(error).mean()),
        'rmse': float(np.sqrt(np.square(error).mean())),
        'mape': demand_mape(actual, predicted),
        'wape': float(np.abs(error).sum() / actual.sum() * 100) if actual.sum() > 0 else None,
    }


def _daily_forecast(name, df, steps):
    values = df['y'].to_numpy(dtype=float)
    if name == 'Prophet':
        if not PROPHET_AVAILABLE:
            raise ImportError('Prophet no está instalado')
        model = Prophet(daily_seasonality=False, weekly_seasonality=len(df) >= 14,
                        yearly_seasonality=False, changepoint_prior_scale=0.05,
                        seasonality_prior_scale=10.0, uncertainty_samples=0)
        model.fit(df)
        future = model.make_future_dataframe(periods=steps, include_history=False)
        forecast = model.predict(future)['yhat'].to_numpy()
    elif name == 'ARIMA':
        if not STATSMODELS_AVAILABLE:
            raise ImportError('ARIMA no está instalado')
        fitted = ARIMA(values, order=(1, 1, 1)).fit()
        if not fitted.mle_retvals.get('converged', False):
            raise ValueError('ARIMA no convergió')
        forecast = fitted.forecast(steps=steps)
    elif name == 'EstacionalSemanal':
        forecast = np.resize(values[-7:], steps)
    elif name == 'Naive':
        forecast = np.full(steps, values[-1] if len(values) else 0.0)
    elif name == 'MediaMovil':
        recent = values[-30:]
        mean = np.average(recent, weights=np.arange(1, len(recent) + 1)) if len(recent) else 0.0
        forecast = np.full(steps, mean)
    else:
        raise ValueError('Algoritmo desconocido')
    forecast = np.asarray(forecast, float)
    if len(forecast) != steps or not np.isfinite(forecast).all():
        raise ValueError('Pronóstico no finito o incompleto')
    return np.maximum(forecast, 0)


def _result(name, daily, horizons):
    return {
        'algoritmo': name,
        'predicciones': {f'{h}_dias': round(float(daily[:h].sum()), 2) for h in horizons},
        'metricas': {'mae': None, 'mape': None, 'rmse': None},
        'confianza': None,
        'serie_diaria': [round(float(value), 4) for value in daily],
    }


def _single(name, df, horizons):
    return _result(name, _daily_forecast(name, df, max(horizons)), horizons)


def prophet_forecast(df, horizons):
    return _single('Prophet', df, horizons)


def arima_forecast(df, horizons):
    return _single('ARIMA', df, horizons)


def moving_average_forecast(df, horizons):
    return _single('MediaMovil', df, horizons)


def naive_forecast(df, horizons):
    return _single('Naive', df, horizons)


def forecast_series(df, horizons=None):
    horizons = [7, 14, 30] if horizons is None else horizons
    if not horizons or any(type(h) is not int or not 1 <= h <= 90 for h in horizons):
        raise ValueError('Horizontes válidos: de 1 a 90 días')
    df = fill_missing_dates(df)
    evaluation = {
        'version': 2, 'estado': 'historial_insuficiente', 'dias_historial': len(df),
        'dias_con_ventas': int((df['y'] > 0).sum()),
        'ultimo_dia': str(df['ds'].max().date()) if len(df) else None,
        'dias_validacion': 0, 'candidatos': {},
        'nota': 'Ventas observadas; no estima ventas perdidas por falta de stock.',
        'inicio_historial': str(df['ds'].min().date()) if len(df) else None,
        'historial_diario': [{'fecha': str(row.ds.date()), 'cantidad': float(row.y)}
                            for row in df.tail(90).itertuples()],
    }
    # Reserve up to 30 complete recent days, with at least 28 days to train.
    validation_days = min(30, len(df) - 28)
    ranked = []
    validation_predictions = {}

    def finish(result):
        first = df['ds'].max().date() + timedelta(days=1) if len(df) else business_today()
        evaluation['pronostico_diario'] = [
            {'fecha': str(first + timedelta(days=index)), 'cantidad': value}
            for index, value in enumerate(result.pop('serie_diaria'))]
        result['evaluacion'] = evaluation
        return result
    if validation_days >= 7 and (df['y'] > 0).sum() >= 7:
        train, valid = df.iloc[:-validation_days], df.iloc[-validation_days:]
        candidates = ['MediaMovil', 'Naive', 'EstacionalSemanal']
        if PROPHET_AVAILABLE:
            candidates.append('Prophet')
        if STATSMODELS_AVAILABLE:
            candidates.append('ARIMA')
        for name in candidates:
            try:
                daily = _daily_forecast(name, train, validation_days)
                metrics = error_metrics(valid['y'].values, daily)
                ranked.append((metrics['mae'], name, metrics))
                validation_predictions[name] = daily
                evaluation['candidatos'][name] = {k: round(v, 4) if v is not None else None for k, v in metrics.items()}
            except Exception as error:
                logger.warning('Evaluación %s no disponible: %s', name, type(error).__name__)
        ranked.sort(key=lambda item: item[0])  # Stable ties favor simple baselines.
        evaluation.update(estado='validacion_temporal', dias_validacion=validation_days,
                          inicio_validacion=str(valid['ds'].iloc[0].date()),
                          fin_validacion=str(valid['ds'].iloc[-1].date()))
    for _, name, metrics in ranked:
        try:
            result = _single(name, df, horizons)
            result['metricas'] = {k: round(metrics[k], 4) if metrics[k] is not None else None for k in ['mae', 'mape', 'rmse']}
            evaluation['wape'] = round(metrics['wape'], 4) if metrics['wape'] is not None else None
            evaluation['horizontes_validados'] = [h for h in horizons if h <= validation_days]
            evaluation['validacion_diaria'] = [
                {'fecha': str(day.date()), 'real': float(actual), 'estimado': round(float(estimate), 4)}
                for day, actual, estimate in zip(valid['ds'], valid['y'], validation_predictions[name])]
            return finish(result)
        except Exception as error:
            logger.warning('Ajuste final %s no disponible: %s', name, type(error).__name__)
    result = moving_average_forecast(df, horizons)
    evaluation['estado'] = 'historial_insuficiente' if not ranked else 'fallback_sin_validacion'
    return finish(result)


def forecast_producto(db: Session, producto_id: str, horizons=None, incluir_simuladas: bool = False):
    if not incluir_simuladas:
        from app.services.observed_history import load_history, load_store_days, forecast_observed
        today = business_today()
        history = load_history(db, producto_id, today)
        result = forecast_observed(history, horizons, today, load_store_days(db, today))
    else:
        history = get_ventas_producto(db, producto_id, incluir_simuladas=incluir_simuladas)
        result = forecast_series(history, horizons)
    result['evaluacion']['origen'] = history.attrs['origen']
    if result['evaluacion']['pronostico_diario'] and history.attrs['origen']['unidad'].lower() in ('und', 'u', 'unidad', 'cja', 'doc'):
        # Integer allocation preserves ceil(cumulative demand) at every horizon.
        # Statistical fitting/validation retain full precision.
        evaluation = result['evaluacion']
        daily = evaluation['pronostico_diario']
        evaluation['pronostico_continuo'] = [dict(row) for row in daily]
        cumulative = np.ceil(np.cumsum([row['cantidad'] for row in daily]) - 1e-9).astype(int)
        allocated = np.diff(np.r_[0, cumulative])
        for row, quantity in zip(daily, allocated):
            row['cantidad'] = int(quantity)
        result['predicciones'] = {key: int(cumulative[int(key.split('_')[0]) - 1]) for key in result['predicciones']}
        evaluation['cantidades_enteras'] = True
    return result
