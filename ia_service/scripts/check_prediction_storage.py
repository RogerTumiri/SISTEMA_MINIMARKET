"""Integration harness; refuses every database except check-branches' disposable DB."""
import os
import sys
from pathlib import Path
from urllib.parse import urlparse
from uuid import uuid4

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
assert urlparse(os.environ['DATABASE_URL']).path.startswith('/mm_test_core_')
from fastapi.testclient import TestClient
from app.main import app


with TestClient(app) as client:
    assert client.get('/health').status_code == 200
    assert client.get('/predicciones/').status_code == 401
    products = []
    for branch in [os.environ['QA_JUMBO'], os.environ['QA_LIDER']]:
        headers = {'x-service-key': os.environ['IA_SERVICE_KEY'],
                   'x-empresa-id': os.environ['QA_COMPANY'], 'x-sucursal-id': branch,
                   'x-usuario-id': os.environ['QA_ACTOR'], 'x-request-id': str(uuid4())}
        response = client.post('/predicciones/ejecutar', headers=headers)
        assert response.status_code == 200
        listing = client.get('/predicciones/', headers=headers)
        assert listing.status_code == 200, listing.text
        body = listing.json()
        assert body['ejecucion'] == {'estado': 'terminado', 'exitosos': 1, 'errores': 0}, body
        assert len(body['data']) == 1
        forecast = body['data'][0]
        assert forecast['evaluacion']['version'] == 2
        assert forecast['metricas']['mae'] is None
        assert forecast['confianza'] is None
        assert set(forecast['predicciones']) == {'7_dias', '14_dias', '30_dias'}
        if products:
            assert forecast['producto_id'] != products[0]
            assert client.get('/predicciones/producto/' + products[0], headers=headers).status_code == 404
            assert forecast['predicciones']['7_dias'] > 0
        else:
            assert forecast['predicciones']['30_dias'] == 0
        products.append(forecast['producto_id'])
print('PASS: FastAPI training, persistence, validation metadata, scoped listing, authentication and branch isolation')
