"""Figura estática de la validación medida y la proyección condicionada."""
import json
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import matplotlib.dates as mdates
from datetime import date

root=Path(__file__).resolve().parents[2]
result=json.loads((root/'tmp/jumbo/pronosticos.json').read_text(encoding='utf-8'))[0]
e=result['evaluacion']
fig,axes=plt.subplots(2,1,figsize=(11,7),layout='constrained')
observed=e['validacion_diaria']
days=[date.fromisoformat(r['fecha']) for r in observed]
axes[0].scatter(days,[r['real'] for r in observed],label='Venta observada',color='#174663',s=26,zorder=3)
axes[0].scatter(days,[r['estimado'] for r in observed],label='Estimación fuera de entrenamiento',color='#cf6b35',marker='x',s=38)
axes[0].set_title(f"Validación cronológica: {len(observed)} días observados | MAE {result['metricas']['mae']:.4f} | WAPE {e['wape']:.2f}%",loc='left',fontsize=11)
axes[0].legend(frameon=False,loc='upper left')
future=e['pronostico_diario']
axes[1].plot([date.fromisoformat(r['fecha']) for r in future],[r['cantidad'] for r in future],color='#247b65',marker='.',linewidth=1.4)
axes[1].set_title('Proyección condicionada a días registrados; no equivale a una compra recomendada',loc='left',fontsize=11)
for ax in axes:
 ax.set_ylabel('Cantidad registrada')
 ax.xaxis.set_major_formatter(mdates.DateFormatter('%d/%m'))
 ax.grid(axis='y',alpha=.2)
 ax.spines[['top','right']].set_visible(False)
 ax.set_ylim(bottom=0)
fig.suptitle(f"JUMBO · {result['nombre']}\nModelo: {result['algoritmo']} · corte {e['ultimo_dia']}",fontsize=16,fontweight='bold')
fig.supxlabel('Fecha local · America/La_Paz. Los días sin observación no se sustituyen por cero.',fontsize=10)
out=root/'docs/evidencias/pronostico-jumbo.png'
fig.savefig(out,dpi=160,facecolor='white')
print(out)
