"""Evidencia reproducible con conexión runtime y contexto RLS, sin secretos."""
import json
from pathlib import Path
from sqlalchemy import text
from app.database.connection import SessionLocal
from app.services.forecasting_service import forecast_producto
from app.api.predicciones import guardar_prediccion

root=Path(__file__).resolve().parents[2]
batch=json.loads((root/'tmp/jumbo/apply.json').read_text(encoding='utf-8'))
scope=batch['scope']
with SessionLocal() as db:
    db.info['scope']=scope
    db.execute(text("UPDATE predicciones_ia SET valido_hasta=CURRENT_DATE WHERE evaluacion->>'version'='3' AND (evaluacion->>'dias_observados')::int<7"))
    db.commit()
    products=db.execute(text("""SELECT producto_id,max(codigo) codigo,max(descripcion) nombre,
      sum(cantidad) cantidad,count(DISTINCT fecha) dias FROM ventas_analiticas
      WHERE origen='JUMBO' AND fecha >= (CURRENT_TIMESTAMP AT TIME ZONE 'America/La_Paz')::date-365 GROUP BY producto_id ORDER BY sum(cantidad) DESC""")).fetchall()
    selected=[products[0], min(products,key=lambda r:r[4])]
    evidence=[]
    for p in selected:
        result=forecast_producto(db,str(p[0]))
        assert result['evaluacion']['origen']['ventas_simuladas']==0
        assert len(result['evaluacion']['pronostico_diario']) == (30 if p == selected[0] else 0)
        guardar_prediccion(db,str(p[0]),result)
        evidence.append({'codigo':p[1],'nombre':p[2],'dias_registrados_total':p[4],**result})
    assert evidence[0]['evaluacion']['estado']=='validacion_temporal'
    assert evidence[1]['evaluacion']['estado']=='historial_insuficiente'
    out=root/'tmp/jumbo/pronosticos.json'
    out.write_text(json.dumps(evidence,ensure_ascii=False,indent=2,allow_nan=False),encoding='utf-8')
    print(json.dumps([{k:r[k] for k in ['codigo','nombre','algoritmo','metricas','predicciones']} for r in evidence],ensure_ascii=False,indent=2))
