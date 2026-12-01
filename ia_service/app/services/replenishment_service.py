"""Explainable stock coverage and whole-item purchase planning."""
from math import ceil, floor
from datetime import date, timedelta
from app.services.forecasting_service import business_today

# A purchase is only computed from a validated forecast whose history reaches
# the last few days; older cut-offs are extrapolations and need review.
MAX_DIAS_DESDE_CORTE = 30


def _review_reason(stock, minimum, evaluation):
    origin = evaluation.get('origen', {})
    if origin.get('stock_requiere_conteo'):
        return 'Falta el conteo físico del stock para calcular una compra.'
    if stock is None or minimum is None:
        return 'Define el stock mínimo del producto para calcular una compra.'
    if evaluation.get('version') != 3:
        return None
    if evaluation.get('estado') != 'validacion_temporal':
        return 'El pronóstico no superó la validación temporal; revisa el producto antes de comprar.'
    last = evaluation.get('ultimo_dia')
    if not last or not 0 <= (business_today() - date.fromisoformat(last)).days <= MAX_DIAS_DESDE_CORTE:
        return 'El historial no llega a los últimos días; confirma las ventas recientes antes de comprar.'
    return None


def replenishment_plan(stock, minimum, predictions, evaluation=None):
    evaluation = evaluation or {}
    reason = _review_reason(stock, minimum, evaluation)
    if reason:
        return {'stock_actual': None if evaluation.get('origen', {}).get('stock_requiere_conteo') else stock,
            'stock_minimo': minimum, 'demanda_30_dias': predictions.get('30_dias'), 'stock_objetivo': None,
            'cantidad_sugerida': 0, 'dias_cobertura': None, 'prioridad': 'requiere_revision',
            'fecha_agotamiento': None, 'motivo': reason}
    stock, minimum = float(stock), float(minimum)
    demand = max(0, ceil(float(predictions.get('30_dias', 0))))
    target = max(demand + ceil(minimum), ceil(minimum * 2))
    quantity = max(0, ceil(target - stock))
    daily = evaluation.get('pronostico_diario', [])
    coverage = None
    if demand > 0:
        coverage = floor(stock / (demand / 30))
        consumed = 0
        for index, row in enumerate(daily[:30]):
            consumed += float(row['cantidad'])
            if consumed > stock:
                coverage = index
                break
    priority = 'suficiente' if quantity == 0 else 'urgente' if stock <= minimum or (coverage is not None and coverage <= 7) else 'planificar'
    return {
        'stock_actual': int(stock) if stock.is_integer() else stock,
        'stock_minimo': ceil(minimum), 'demanda_30_dias': demand,
        'stock_objetivo': target, 'cantidad_sugerida': quantity,
        'dias_cobertura': coverage, 'prioridad': priority,
        'fecha_agotamiento': str(business_today() + timedelta(days=coverage)) if coverage is not None and coverage <= 30 else None,
        'motivo': f'Cubrir {demand} unidades estimadas para 30 días y mantener al menos {ceil(minimum)} de reserva.' if demand else 'Mantener el stock de reserva configurado; no se estima consumo con este historial.',
    }
