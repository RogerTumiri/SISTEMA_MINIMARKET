"""Compute all real catalog forecasts and save auditable scenario evidence."""
import json
from pathlib import Path
from sqlalchemy import text
from app.database.connection import SessionLocal
from app.services.forecasting_service import forecast_producto, business_today
from app.api.predicciones import guardar_prediccion

root=Path(__file__).resolve().parents[2]
scope=json.loads((root/'tmp/jumbo/apply.json').read_text(encoding='utf-8'))['scope']
summary={'fecha':str(business_today()),'procesados':0,'con_pronostico':0,'insuficientes':0,'errores':[]}
with SessionLocal() as db:
    db.info['scope']=scope
    before=db.execute(text('SELECT id,stock_actual,stock_requiere_conteo FROM productos ORDER BY id')).fetchall()
    movements=db.execute(text('SELECT count(*) FROM movimientos_inventario')).scalar()
    purchases=db.execute(text('SELECT count(*) FROM compras')).scalar()
    products=db.execute(text('''SELECT p.id FROM productos p LEFT JOIN ventas_analiticas v ON v.producto_id=p.id
        WHERE p.activo AND p.deleted_at IS NULL GROUP BY p.id ORDER BY count(v.fecha) DESC,p.id''')).fetchall()
    for row in products:
        pid=str(row[0])
        try:
            result=forecast_producto(db,pid)
            assert result['evaluacion']['origen']['ventas_simuladas']==0
            guardar_prediccion(db,pid,result)
            summary['procesados']+=1
            summary['con_pronostico' if result['predicciones'] else 'insuficientes']+=1
        except Exception as error:
            db.rollback()
            summary['errores'].append({'producto_id':pid,'tipo':type(error).__name__})
        if summary['procesados']%50==0:
            print(json.dumps(summary),flush=True)
    after=db.execute(text('SELECT id,stock_actual,stock_requiere_conteo FROM productos ORDER BY id')).fetchall()
    assert before==after
    assert db.execute(text('SELECT count(*) FROM movimientos_inventario')).scalar()==movements
    assert db.execute(text('SELECT count(*) FROM compras')).scalar()==purchases
    summary['stock_compras_movimientos_intactos']=True
    summary['catalogo_total']=len(products)
    out=root/'docs/evidencias'
    (out/'preparacion-pronosticos.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps(summary,ensure_ascii=False,indent=2),flush=True)
    if summary['errores']:
        raise RuntimeError('Revisar los errores informados')
