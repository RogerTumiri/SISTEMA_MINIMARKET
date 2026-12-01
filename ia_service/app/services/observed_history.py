"""Pronóstico diario por producto con el historial real (POS + importado).

Calendario: si la tienda registró ventas un día (de cualquier producto) y este
producto no aparece, ese día vendió 0. Un día sin ningún registro de la tienda
sigue siendo desconocido (NaN): nunca se inventan ceros por cierres o falta de
datos. Sin calendario de la tienda, solo los días del producto son conocidos.

Selección: validación cronológica en hasta 3 ventanas de 30 días. Gana el menor
promedio de MAE diario + |sesgo|, para no premiar modelos que pronostican 0 en
productos de venta esporádica ni modelos que inflan la demanda.
"""
from datetime import timedelta
import numpy as np
import pandas as pd
from sqlalchemy import text

WINDOW_DAYS = 365
MIN_SALE_DAYS = 7           # días con venta para publicar un número
FOLD_DAYS = 30              # largo de cada ventana de validación
MAX_FOLDS = 3
MIN_TRAIN_OBSERVED = 28
MIN_VALID_OBSERVED = 7
ARIMA_MIN_SALE_DAYS = 14    # modelos de series continuas: no aportan con pocas ventas
RICH_MIN_SALE_DAYS = 30     # Prophet y Holt-Winters
SIMPLE = ['MediaMovil', 'Naive', 'EstacionalSemanal', 'CrostonSBA', 'TSB']
NAIVE_MIN_SALE_SHARE = 0.5  # repetir el último día solo sirve si casi siempre hay venta


def load_history(db, product_id, today, days=WINDOW_DAYS):
    product = db.execute(text("""SELECT u.simbolo,p.stock_requiere_conteo,p.stock_minimo
        FROM productos p LEFT JOIN unidades_medida u ON u.id=p.unidad_medida_id
        WHERE p.id=:pid AND p.activo AND p.deleted_at IS NULL"""), {'pid': product_id}).fetchone()
    if product is None:
        raise LookupError('Producto no disponible en esta sucursal')
    rows = db.execute(text("""SELECT fecha,sum(cantidad) y,
        count(*) FILTER(WHERE origen='JUMBO') importadas,count(*) FILTER(WHERE origen='POS') pos
        FROM ventas_analiticas WHERE producto_id=:pid AND fecha>=:start AND fecha<:today
        GROUP BY fecha ORDER BY fecha"""), {'pid': product_id, 'start': today-timedelta(days=days), 'today': today}).fetchall()
    frame = pd.DataFrame(rows, columns=['ds', 'y', 'importadas', 'pos'])
    frame['ds'] = pd.to_datetime(frame['ds'])
    frame['y'] = pd.to_numeric(frame['y']).astype(float)
    frame.attrs['origen'] = {'tipo': 'real', 'ventas_simuladas': 0,
        'lineas_importadas': int(frame['importadas'].sum()), 'lineas_pos': int(frame['pos'].sum()),
        'unidad': product[0] or 'cantidad registrada (unidad por confirmar)',
        'stock_requiere_conteo': bool(product[1]), 'stock_minimo_desconocido': product[2] is None}
    return frame


def load_store_days(db, today, days=WINDOW_DAYS):
    """Días en que la sucursal registró alguna venta real (RLS limita la sucursal)."""
    rows = db.execute(text("""SELECT DISTINCT fecha FROM ventas_analiticas
        WHERE fecha>=:start AND fecha<:today ORDER BY 1"""),
        {'start': today-timedelta(days=days), 'today': today}).fetchall()
    return [pd.Timestamp(row[0]) for row in rows]


# ---------------------------------------------------------------- modelos
def _croston(values, alpha=0.1, sba=True):
    """Croston (con corrección SBA): tamaño medio / intervalo medio entre ventas."""
    sales = np.flatnonzero(values > 0)
    if not len(sales):
        return 0.0
    size, interval, gap = values[sales[0]], float(sales[0] + 1), 1
    for value in values[sales[0] + 1:]:
        if value > 0:
            size += alpha * (value - size)
            interval += alpha * (gap - interval)
            gap = 1
        else:
            gap += 1
    rate = size / interval
    return rate * (1 - alpha / 2) if sba else rate


def _tsb(values, alpha=0.1, beta=0.05):
    """Teunter-Syntetos-Babai: probabilidad de venta × tamaño; baja si deja de venderse."""
    sales = values[values > 0]
    if not len(sales):
        return 0.0
    size, probability = sales[0], len(sales) / len(values)
    for value in values:
        if value > 0:
            probability += beta * (1 - probability)
            size += alpha * (value - size)
        else:
            probability -= beta * probability
    return probability * size


def _steps_from(train, dates):
    start = train.ds.max() + pd.Timedelta(days=1)
    return start, (dates.max() - start).days + 1


def _predict(name, train, dates):
    """Estimación diaria para `dates` usando solo `train` (ds, y con NaN desconocido)."""
    from app.services import forecasting_service as engines
    observed = train.dropna(subset=['y'])
    if not len(observed):
        return np.zeros(len(dates))
    values = observed.y.to_numpy(float)
    if name == 'MediaMovil':
        recent = values[-30:]
        return np.full(len(dates), np.average(recent, weights=np.arange(1, len(recent) + 1)))
    if name == 'Naive':
        return np.full(len(dates), values[-1])
    if name == 'EstacionalSemanal':
        # El día de la semana sale del calendario, no de la posición en la serie.
        recent = observed.tail(90)
        by_day = recent.groupby(recent.ds.dt.dayofweek).y.mean()
        return np.array([by_day.get(d.weekday(), recent.y.mean()) for d in dates])
    if name == 'CrostonSBA':
        return np.full(len(dates), _croston(values))
    if name == 'TSB':
        return np.full(len(dates), _tsb(values))
    if name == 'Prophet':
        model = engines.Prophet(daily_seasonality=False, weekly_seasonality=True,
                                yearly_seasonality=False, uncertainty_samples=0)
        model.fit(observed[['ds', 'y']])
        return np.maximum(0, model.predict(pd.DataFrame({'ds': dates})).yhat.to_numpy())
    if name == 'ARIMA':
        model = engines.ARIMA(train.y.to_numpy(), order=(1, 1, 1)).fit()
        if not model.mle_retvals.get('converged', False):
            raise ValueError('ARIMA no convergió')
        start, steps = _steps_from(train, dates)
        return np.maximum(0, np.asarray(model.forecast(steps)))[(dates - start).days]
    if name == 'HoltWinters':
        # Nivel + estacionalidad semanal; los días desconocidos se completan con
        # el promedio de su día de la semana solo para poder ajustar el modelo.
        series = train.set_index('ds').y
        weekday_mean = series.groupby(series.index.dayofweek).transform('mean')
        filled = series.fillna(weekday_mean).fillna(series.mean()).to_numpy(float)
        fitted = engines.ExponentialSmoothing(filled, trend=None, seasonal='add', seasonal_periods=7,
                                              initialization_method='estimated').fit()
        start, steps = _steps_from(train, dates)
        return np.maximum(0, np.asarray(fitted.forecast(steps)))[(dates - start).days]
    raise ValueError(name)


def _candidates(sale_days, observed_days):
    from app.services import forecasting_service as engines
    names = list(SIMPLE)
    if not observed_days or sale_days / observed_days < NAIVE_MIN_SALE_SHARE:
        names.remove('Naive')  # en venta esporádica pronosticaría 0 o la última venta cada día
    if engines.STATSMODELS_AVAILABLE and sale_days >= ARIMA_MIN_SALE_DAYS:
        names.append('ARIMA')
    if sale_days >= RICH_MIN_SALE_DAYS and observed_days >= 8 * 7:
        if engines.STATSMODELS_AVAILABLE:
            names.append('HoltWinters')
        if engines.PROPHET_AVAILABLE:
            names.append('Prophet')
    return names


def _score(actual, estimate):
    """MAE + |sesgo| por día: penaliza tanto el error diario como el total del período."""
    error = np.asarray(estimate, float) - np.asarray(actual, float)
    return float(np.abs(error).mean() + abs(error.mean()))


def _folds(series, last):
    folds = []
    for index in range(MAX_FOLDS):
        end = pd.Timestamp(last) - pd.Timedelta(days=index * FOLD_DAYS)
        cutoff = end - pd.Timedelta(days=FOLD_DAYS - 1)
        train = series[series.ds < cutoff]
        valid = series[(series.ds >= cutoff) & (series.ds <= end)].dropna(subset=['y'])
        if train.y.notna().sum() < MIN_TRAIN_OBSERVED or len(valid) < MIN_VALID_OBSERVED:
            break
        folds.append((train, valid))
    return folds


def _rounded(metrics):
    return {k: round(v, 4) if v is not None else None for k, v in metrics.items()}


def forecast_observed(frame, horizons, today, store_days=None):
    from app.services import forecasting_service as engines
    horizons = horizons or [7, 14, 30]
    if any(type(h) is not int or not 1 <= h <= 90 for h in horizons):
        raise ValueError('Horizontes válidos de 1 a 90 días')
    if not np.isfinite(frame['y']).all() or (frame['y'] < 0).any():
        raise ValueError('Historial inválido')
    data = frame[['ds', 'y']].sort_values('ds').copy()
    calendar = None
    if data.empty:
        last, series = None, data
    else:
        data = data.groupby('ds', as_index=False)['y'].sum()
        if store_days:
            calendar = pd.DatetimeIndex(store_days).union(pd.DatetimeIndex(data.ds))
            calendar = calendar[calendar >= data.ds.min()]
        last = (calendar.max() if calendar is not None else data.ds.max()).date()
        index = pd.date_range(data.ds.min(), last)
        values = data.set_index('ds').y.reindex(index)
        if calendar is not None:
            values[index.isin(calendar) & values.isna()] = 0.0
        series = values.rename_axis('ds').rename('y').reset_index()
    observed = int(series.y.notna().sum()) if len(series) else 0
    sale_days = int((data.y > 0).sum())
    evaluation = {'version': 3, 'estado': 'historial_insuficiente', 'dias_historial': len(series),
        'dias_observados': observed, 'dias_desconocidos': len(series) - observed, 'dias_con_ventas': sale_days,
        'ultimo_dia': str(last) if last else None, 'inicio_historial': str(data.ds.min().date()) if len(data) else None,
        'ventana_dias': WINDOW_DAYS, 'dias_validacion': 0, 'ventanas_validacion': 0, 'candidatos': {},
        'origen': frame.attrs.get('origen', {}),
        'calendario': 'dias_tienda' if calendar is not None else 'dias_producto',
        'politica_fechas': ('Día con ventas registradas en la tienda y sin venta del producto = 0. '
                            'Día sin ningún registro de la tienda = desconocido; no entra en entrenamiento ni métricas.'
                            if calendar is not None else
                            'Sin registro = desconocido. Entrenamiento y métricas solo sobre observaciones.'),
        'criterio_seleccion': f'Menor promedio de MAE + |sesgo| en hasta {MAX_FOLDS} ventanas cronológicas de {FOLD_DAYS} días.',
        'nota': 'Ventas registradas: no mide demanda perdida por falta de stock.',
        'dias_desde_ultimo_registro': (today - last).days if last else None,
        'corte_desactualizado': last is None or last < today - timedelta(days=1),
        'historial_diario': [{'fecha': str(r.ds.date()), 'cantidad': float(r.y), 'observado': True}
                             for r in series.dropna(subset=['y']).tail(90).itertuples()]}
    if sale_days < MIN_SALE_DAYS:
        evaluation.update(pronostico_diario=[], horizontes_validados=[], wape=None,
            nota=f'Menos de {MIN_SALE_DAYS} días con ventas en la ventana: no se publica un pronóstico numérico ni una recomendación de compra.')
        return {'algoritmo': 'MediaMovil', 'confianza': None, 'metricas': {'mae': None, 'rmse': None, 'mape': None},
                'predicciones': {}, 'evaluacion': evaluation}

    folds = _folds(series, last)
    ranked = []  # (puntaje, orden, nombre, métricas de la ventana más reciente, estimaciones, componentes)
    fold_estimates = {}
    if folds:
        for order, name in enumerate(_candidates(sale_days, observed)):
            try:
                estimates = [_predict(name, train, pd.DatetimeIndex(valid.ds)) for train, valid in folds]
                if not all(np.isfinite(e).all() for e in estimates):
                    raise ValueError('No finito')
            except Exception as error:
                evaluation['candidatos'][name] = {'error': type(error).__name__}
                continue
            fold_estimates[name] = estimates
            score = float(np.mean([_score(valid.y, e) for (_, valid), e in zip(folds, estimates)]))
            recent = engines.error_metrics(folds[0][1].y, estimates[0])
            ranked.append((score, order, name, recent, estimates[0], None))
            bias = float(np.mean(estimates[0] - folds[0][1].y.to_numpy(float)))
            evaluation['candidatos'][name] = {**_rounded(recent), 'sesgo': round(bias, 4), 'puntaje': round(score, 4)}
        ranked.sort(key=lambda r: (r[0], r[1]))  # Empates: gana el modelo más simple.
        if len(ranked) >= 2:
            # Combinado: promedio de los dos mejores; solo gana si valida mejor que ambos.
            first, second = ranked[0][2], ranked[1][2]
            estimates = [(a + b) / 2 for a, b in zip(fold_estimates[first], fold_estimates[second])]
            score = float(np.mean([_score(valid.y, e) for (_, valid), e in zip(folds, estimates)]))
            recent = engines.error_metrics(folds[0][1].y, estimates[0])
            bias = float(np.mean(estimates[0] - folds[0][1].y.to_numpy(float)))
            evaluation['candidatos']['Combinado'] = {**_rounded(recent), 'sesgo': round(bias, 4), 'puntaje': round(score, 4),
                                                     'componentes': [first, second]}
            ranked.append((score, len(ranked) + 100, 'Combinado', recent, estimates[0], (first, second)))
            ranked.sort(key=lambda r: (r[0], r[1]))
        valid0 = folds[0][1]
        evaluation.update(dias_validacion=len(valid0), ventanas_validacion=len(folds),
            inicio_validacion=str(valid0.ds.min().date()), fin_validacion=str(valid0.ds.max().date()),
            dias_entrenamiento_observados=int(folds[0][0].y.notna().sum()))

    dates = pd.date_range(today, periods=max(horizons))
    metrics = {'mae': None, 'rmse': None, 'mape': None, 'wape': None}
    chosen = 'MediaMovil'
    daily = _predict(chosen, series, dates)
    for _, _, name, measures, estimates, parts in ranked:
        try:
            forecast = (np.mean([_predict(p, series, dates) for p in parts], axis=0) if parts
                        else _predict(name, series, dates))
            if not np.isfinite(forecast).all():
                raise ValueError('No finito')
        except Exception:
            continue
        daily, chosen, metrics = forecast, name, measures
        if parts:
            evaluation['componentes'] = list(parts)
        evaluation['estado'] = 'validacion_temporal'
        evaluation['validacion_diaria'] = [{'fecha': str(r.ds.date()), 'real': float(r.y), 'estimado': round(float(p), 4)}
                                           for r, p in zip(folds[0][1].itertuples(), estimates)]
        break
    evaluation['wape'] = round(metrics['wape'], 4) if metrics['wape'] is not None else None
    evaluation['pronostico_diario'] = [{'fecha': str(d.date()), 'cantidad': round(float(y), 4)} for d, y in zip(dates, daily)]
    evaluation['horizontes_validados'] = []  # Métricas diarias; las sumas por horizonte no se validan aparte.
    return {'algoritmo': chosen, 'confianza': None,
            'metricas': {k: round(metrics[k], 4) if metrics[k] is not None else None for k in ['mae', 'rmse', 'mape']},
            'predicciones': {f'{h}_dias': round(float(daily[:h].sum()), 2) for h in horizons}, 'evaluacion': evaluation}
