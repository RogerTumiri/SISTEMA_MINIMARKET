from unittest.mock import Mock
import json
from app.api import predicciones as api


def test_requested_test_history_can_create_a_linked_purchase_plan():
    db = Mock()
    db.execute.return_value.fetchone.side_effect = [(10, 5), None, ('forecast-id',)]
    api.generar_sugerencias(db, {'id': 'product'}, {'predicciones': {'30_dias': 100}, 'evaluacion': {'origen': {'ventas_simuladas': 50}}})
    query, params = db.execute.call_args.args
    assert 'INSERT INTO sugerencias_recompra' in str(query)
    assert params['cant'] == 95 and params['prediction'] == 'forecast-id'
    db.commit.assert_called_once()


def test_recalculation_updates_pending_plan_without_duplicating_it():
    db = Mock()
    db.execute.return_value.fetchone.side_effect = [(10, 5), ('existing', 'PENDIENTE'), ('new-forecast',)]
    api.generar_sugerencias(db, {'id': 'product'}, {'predicciones': {'30_dias': 50}})
    query, params = db.execute.call_args.args
    assert 'UPDATE sugerencias_recompra' in str(query)
    assert params['id'] == 'existing' and params['cant'] == 45


def test_approved_plan_is_not_overwritten_by_recalculation():
    db = Mock()
    db.execute.return_value.fetchone.side_effect = [(10, 5), ('approved', 'APROBADA')]
    api.generar_sugerencias(db, {'id': 'product'}, {'predicciones': {'30_dias': 50}})
    assert db.execute.call_count == 2


def test_failed_product_rolls_back_before_next_product(monkeypatch):
    db = Mock()
    monkeypatch.setattr(api, 'get_all_productos', lambda db: [{'id': 'a', 'nombre': 'A'}, {'id': 'b', 'nombre': 'B'}])
    calls = []
    def forecast(db, pid, horizons):
        if pid == 'a':
            raise RuntimeError('query failure')
        assert db.rollback.call_count == 1
        calls.append(pid)
        return {}
    monkeypatch.setattr(api, 'forecast_producto', forecast)
    monkeypatch.setattr(api, 'guardar_prediccion', lambda *args: None)
    monkeypatch.setattr(api, 'generar_sugerencias', lambda *args: None)
    assert api.ejecutar_predicciones_bg(db) == {'exitosos': 1, 'errores': 1}
    assert calls == ['b']


def test_background_has_own_session_and_copied_branch_context(monkeypatch):
    db = Mock()
    context = Mock()
    context.__enter__ = Mock(return_value=db)
    context.__exit__ = Mock(return_value=False)
    db.info = {}
    scope = {'empresa_id': 'company', 'sucursal_id': 'branch', 'usuario_id': 'admin'}
    monkeypatch.setattr(api, 'SessionLocal', lambda: context)
    def execute(session):
        assert session is db
        assert session.info['scope'] == scope
        assert session.info['scope'] is not scope
        return {'exitosos': 1, 'errores': 0}
    monkeypatch.setattr(api, 'ejecutar_predicciones_bg', execute)
    api.ejecutar_en_sesion_propia(scope)
    assert api._jobs[('company', 'branch')]['estado'] == 'terminado'
    context.__exit__.assert_called_once()


def test_prediction_persists_null_errors_and_compact_validation_summary():
    db = Mock()
    summary = {'version': 2, 'estado': 'historial_insuficiente', 'dias_historial': 3}
    result = {'algoritmo': 'MediaMovil', 'predicciones': {'7_dias': 7, '14_dias': 14, '30_dias': 30},
              'metricas': {'mae': None, 'mape': None, 'rmse': None}, 'confianza': None, 'evaluacion': summary}
    api.guardar_prediccion(db, 'product', result)
    assert db.execute.call_count == 3
    for call in db.execute.call_args_list:
        params = call.args[1]
        assert params['mae'] is None and params['conf'] is None
        assert json.loads(params['eval']) == summary
    db.commit.assert_called_once()
