"""Exercise the installed forecasting engines, including their native runtime."""
import math

import pandas as pd
import pytest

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
    assert all(math.isfinite(value) for value in result["metricas"].values())


@pytest.mark.parametrize("predict", [prophet_forecast, arima_forecast])
def test_forecasting_with_days_without_sales(predict):
    history = pd.DataFrame({
        "ds": pd.date_range("2026-01-01", periods=35),
        "y": [0, 0, 0, 3, 0, 0, 8] * 5,
    })
    result = predict(history, [7, 14, 30])
    assert result["metricas"]["mape"] < 1000
    assert 0 <= result["confianza"] <= 100
    assert all(math.isfinite(value) and value >= 0 for value in result["predicciones"].values())
