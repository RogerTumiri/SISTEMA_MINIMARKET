"""Diagramas UML y arquitectura. DOT es la fuente que renderiza Graphviz."""
from pathlib import Path
import json,re,html,textwrap

ROOT=Path(r'D:\app\03_PROYECTO_MINIMARKET')
SYS=ROOT/'minimarket-system'
OUT=ROOT/'tmp_guia_imagenes'/'diagramas_uml'
OUT.mkdir(parents=True,exist_ok=True)
BLUE='#3B6FF0'; NAVY='#1A3A8F'; PALE='#EBF0FE'; GRAY='#5A6478'; INK='#1A1F36'; BORDER='#BDD0FA'
JOBS=[]
def q(s): return json.dumps(s,ensure_ascii=False)
def esc(s): return html.escape(s,quote=False)
def header(direction='TB',extra=''):
    return f'''digraph G {{
graph [rankdir={direction}, bgcolor="white", pad="0.3", nodesep="0.45", ranksep="0.65", fontname="Arial", fontsize=20, compound=true, {extra}];
node [fontname="Arial", fontsize=17, fontcolor="{INK}", color="{NAVY}", penwidth=1.3, style="filled", fillcolor="{PALE}", shape=box, margin="0.16,0.1"];
edge [fontname="Arial", fontsize=13, color="{GRAY}", fontcolor="{GRAY}", penwidth=1.2, arrowsize=0.7];
'''
def job(key,title,body,engine='dot',note='',files=''):
    source=body if body.startswith('digraph') else header()+body+'\n}'
    (OUT/f'{key}.dot').write_text(source,encoding='utf-8')
    data=dict(key=key,title=title,engine=engine,dot=str(OUT/f'{key}.dot'),path=str(OUT/f'{key}.png'),svg=str(OUT/f'{key}.svg'),source=source,note=note,files=files)
    JOBS.append(data); return data
def node(name,label,shape='box',**attrs):
    return f'{name} [label={q(label)}, shape={shape}'+''.join(f', {k}={q(str(v))}' for k,v in attrs.items())+'];\n'
def edge(a,b,label='',**attrs):
    return f'{a} -> {b} [label={q(label)}'+''.join(f', {k}={q(str(v))}' for k,v in attrs.items())+'];\n'

# Arquitectura multicapa: las conexiones comercial e identidad acceden a la misma BD.
arch=header('TB')+f'''
subgraph cluster_presentacion {{ label="Capa de presentación"; color="{BORDER}"; style="rounded";
 web [label="Flutter Web\nNavegador",shape=component]; movil [label="Flutter Android\nAplicación móvil",shape=component]; {{rank=same;web;movil;}}
}}
subgraph cluster_api {{ label="Capa de aplicación · Node.js / Express"; color="{BLUE}"; style="rounded";
 rutas [label="Rutas y controladores\nREST /api/v1"];
 negocio [label="Servicios y módulos\nLógica de negocio"];
 acceso [label="TypeORM / SQL\nContexto empresa y sucursal"];
 identidad [label="Autenticación\nContraseña + TOTP"];
 socket [label="Socket.IO\nEvento venta.nueva",shape=component];
 rutas -> negocio -> acceso; rutas -> identidad;
 negocio -> socket [label="al finalizar respuesta"];
}}
subgraph cluster_datos {{ label="Capa de persistencia"; color="{BORDER}"; style="rounded";
 core [label="PostgreSQL · minimarket_db\nDatos comerciales + identidad\nRLS por empresa y sucursal",shape=cylinder];
 auditdb [label="PostgreSQL · minimarket_audit\naudit_events",shape=cylinder];
 archivos [label="Disco del backend\nuploads/qr + img/productos",shape=folder];
 {{rank=same; core;auditdb;archivos;}}
}}
subgraph cluster_servicios {{ label="Servicios de apoyo"; color="{BORDER}"; style="rounded";
 ia [label="Python / FastAPI\nProphet · ARIMA · respaldos",shape=component];
 worker [label="Worker de auditoría\nOutbox → cadena firmada",shape=component];
 redis [label="Redis\nConexión y ping al arranque",shape=cylinder,style="filled,dashed",fillcolor="#F5F7FB"];
}}
web -> rutas [label="HTTP / JSON"]; movil -> rutas [label="HTTP / JSON"];
acceso -> core [label="cuenta comercial"];
identidad -> core [label="cuenta de identidad"];
rutas -> ia [label="HTTP + clave de servicio\ny ámbito de empresa"];
ia -> core [label="SQLAlchemy"];
core -> worker [label="audit_outbox"]; worker -> auditdb [label="audit_append"];
rutas -> auditdb [label="lector exclusivo de auditoría"];
rutas -> archivos [label="QR + fotos WebP / miniaturas"];
rutas -> redis [style=dashed,label="disponibilidad"];
}}
'''
job('arquitectura','Arquitectura multicapa actual',arch,note='La identidad usa una conexión restringida a la base comercial; no constituye una tercera base. Socket.IO está en el mismo servidor HTTP de Express. Flutter escucha eventos de ventas y caja, y actualiza sus consultas al reconectar. Redis se inicializa, pero el flujo actual de sesiones se valida en PostgreSQL.',files='backend/src/main.ts; backend/src/database/data-source.ts; backend/src/modules/auth/auth.service.ts; backend/src/modules/ia/ia.routes.ts; backend/src/modules/auditoria/worker.ts; backend/src/modules/configuracion/configuracion.routes.ts')

def fixed_header():
    return header(extra='layout=neato, overlap=true, splines=line, outputorder=edgesfirst')
def fixed(name,label,x,y,w=2.2,h=.6,shape='box',**attrs):
    return node(name,label,shape,pos=f'{x},{y}!',pin='true',width=w,height=h,**attrs)
def point(name,x,y): return fixed(name,'',x,y,.001,.001,'point',style='invis')
def actor(name,label,x,y):
    s=fixed(name+'_head','',x,y+.35,.22,.22,'circle',fillcolor='white',fixedsize='true')
    coords={'neck':(x,y+.22),'body':(x,y-.2),'left':(x-.24,y-.49),'right':(x+.24,y-.49),'arm1':(x-.29,y),'arm2':(x+.29,y)}
    for k,(a,b) in coords.items(): s+=point(name+'_'+k,a,b)
    for a,b in [('neck','body'),('body','left'),('body','right'),('arm1','arm2')]: s+=edge(name+'_'+a,name+'_'+b,dir='none')
    s+=fixed(name+'_label',label,x,y-.76,2,.3,'plaintext',fontsize=17,fillcolor='white')
    return s

uc=fixed_header()
uc+=fixed('boundary','Sistema de minimarket',7,5.1,11,10,'box',style='solid',labelloc='t',fontsize=22)
uc+=actor('admin','Administrador',.2,6.8)+actor('seller','Vendedor',14.1,7.8)+actor('auditor','Auditor general',14.1,1.8)
usecases=[('prod','Gestionar productos',4.1,8.6),('inv','Consultar y ajustar\ninventario',4.1,7.35),('buy','Registrar, aprobar\ny recibir compras',4.1,6.1),('supply','Gestionar proveedores',4.1,4.85),('users','Gestionar usuarios\ny configuración',4.1,3.6),('reports','Consultar y exportar\nreportes',4.1,2.35),('ai','Ejecutar predicciones y\ndecidir recompra',4.1,1.1),('sale','Registrar venta',9.5,8.6),('scan','Leer código de barras',9.5,7.35),('cash','Abrir y cerrar caja',9.5,6.1),('receipt','Consultar venta propia\ny emitir recibo',9.5,4.85),('login','Iniciar sesión\ncon TOTP',9.5,3.6),('audit','Consultar y verificar\nauditoría',9.5,1.1)]
for name,label,x,y in usecases: uc+=fixed(name,label,x,y,3.5,.8,'ellipse')
for name,*_ in usecases[:7]: uc+=edge('admin_body',name,dir='none')
for name in ['sale','scan','cash','receipt','login']: uc+=edge('seller_body',name,dir='none')
for name in ['audit','login']: uc+=edge('auditor_body',name,dir='none')
for n,x,y in [('g1',-.8,7.02),('g2',-.8,10.7),('g3',14.1,10.7)]: uc+=point(n,x,y)
uc+=edge('admin_neck','g1',dir='none')+edge('g1','g2',dir='none')+edge('g2','g3',dir='none')+edge('g3','seller_head',arrowhead='empty',arrowsize='1.6')
uc+='}'
job('casos','Casos de uso y actores reales',uc,'neato',note='La generalización de actor expresa que el administrador puede realizar las operaciones comerciales del vendedor. AUDITOR_GENERAL tiene acceso exclusivo a auditoría. No se atribuye al vendedor acceso a IA, reportes administrativos ni inventario.',files='frontend/lib/core/navigation/app_modules.dart; backend/src/modules/*/*.routes.ts; backend/src/shared/middleware/business-context.middleware.ts')

def class_table(name,attrs,kind='entity'):
    rows=''.join(f'<TR><TD ALIGN="LEFT">{esc(a)}</TD></TR>' for a in attrs)
    if kind=='entity': rows='<TR><TD ALIGN="LEFT">'+'<BR ALIGN="LEFT"/>'.join(esc(a) for a in attrs)+'<BR ALIGN="LEFT"/></TD></TR>'
    return f'<<TABLE BORDER="0" CELLBORDER="1" CELLSPACING="0" CELLPADDING="7" COLOR="{NAVY}"><TR><TD BGCOLOR="{NAVY}"><FONT COLOR="white"><B>{esc(name)}</B></FONT></TD></TR><TR><TD><FONT COLOR="{GRAY}" POINT-SIZE="12">«{kind}»</FONT></TD></TR>{rows}</TABLE>>'

classes={}
for f in sorted((SYS/'backend/src/database/entities').glob('*.entity.ts')):
    src=f.read_text(encoding='utf-8'); m=re.search(r'export class (\w+)',src)
    if not m: continue
    name=m.group(1)
    attrs=[(a,t,optional=='?') for a,optional,t in re.findall(r'^\s{2}(\w+)([!?]?):\s*(\w+(?:\[\])?);',src,re.M) if t in ('string','number','boolean','Date')]
    rels=[]
    for m2 in re.finditer(r'@ManyToOne\(\(\)\s*=>\s*(\w+)(.*?)@JoinColumn\(\{ name: [\'"]([^\'"]+)[\'"] \}\)',src,re.S):
        rels.append((m2.group(1),m2.group(3),'nullable: true' in m2.group(2)))
    classes[name]=dict(attrs=attrs,rels=rels,source=f.name)
def class_graph(names,compact=False):
    s=header('TB',extra='splines=polyline')
    for name in names:
        attrs=classes[name]['attrs']; selected=attrs[:4] if compact else attrs
        if compact:
            special={'Producto':['id','codigo_barras','nombre','precio_venta','stock_actual','stock_minimo'],'Venta':['id','numero_recibo','total','estado'],'Compra':['id','fecha_compra','total','estado'],'Usuario':['id','username','activo','rol_id'],'Caja':['id','estado','monto_apertura','monto_cierre']}
            if name in special: selected=[a for a in attrs if a[0] in special[name]]
        labels=[f'+ {a}{"?" if opt else ""}: {t}' for a,t,opt in selected]
        if name=='Producto': labels+=['+ estado_stock: string {lectura}']
        s+=f'{name} [shape=plain,label={class_table(name,labels)}];\n'
    for name in names:
        for target,fk,nullable in classes[name]['rels']:
            if target in names: s+=edge(target,name,'',dir='none',taillabel='0..1' if nullable else '1',headlabel='0..*',labeldistance='1.9',labelangle='24')
    return s+'}'
job('clases','Clases de dominio implementadas',class_graph(list(classes),True),note='Se representan las 15 clases @Entity de TypeORM, con atributos principales y asociaciones verificadas. No se inventan clases Empresa, Lote o PrediccionDemanda: sus tablas se gestionan mediante SQL y se muestran en el ER. empresa_id y sucursal_id se añaden por migración; no están declarados como propiedades en estas clases.',files='backend/src/database/entities/*.entity.ts; backend/src/database/migrations/003_integrity.sql')

def sequence_sheet(key,title,participants,steps,note='',files=''):
    # Cada mensaje es una arista DOT posicionada entre líneas de vida.
    width=12.3; dx=width/(len(participants)-1); xs=[i*dx for i in range(len(participants))]
    gap=.62; top=len(steps)*gap+1.1
    s=fixed_header()
    for i,p in enumerate(participants):
        s+=fixed(f'p{i}',p,xs[i],top,2.35,.6,fontsize=17)
        s+=fixed(f'b{i}',p,xs[i],-.6,2.35,.6,fontsize=17)
        s+=point(f'life{i}a',xs[i],top-.35)+point(f'life{i}b',xs[i],-.25)
        s+=edge(f'life{i}a',f'life{i}b',dir='none',style='dashed',color='#90AFF7')
    for n,(a,b,text,kind) in enumerate(steps):
        y=top-1.0-n*gap
        s+=point(f's{n}',xs[a],y)+point(f't{n}',xs[b],y)
        if a==b:
            s+=point(f'u{n}',xs[a]+.65,y)+point(f'v{n}',xs[a]+.65,y-.21)+point(f'z{n}',xs[a],y-.21)
            s+=edge(f's{n}',f'u{n}',dir='none')+edge(f'u{n}',f'v{n}',dir='none')+edge(f'v{n}',f'z{n}')
            tx=xs[a]+1.55; tw=2.5
        else:
            s+=edge(f's{n}',f't{n}',style='dashed' if kind=='return' else 'solid',arrowhead='open' if kind=='return' else 'normal')
            tx=(xs[a]+xs[b])/2; tw=max(2.2,abs(xs[a]-xs[b])-.1)
            s+=fixed(f'act{n}','',xs[b],y-.08,.08,.23,'box',fillcolor='#BDD0FA',color=NAVY,penwidth='.6',fixedsize='true')
        maxchars=max(28,int(tw*10.3))
        lines='\n'.join(textwrap.wrap(f'{n+1}. {text}',maxchars))
        s+=fixed(f'label{n}',lines,tx,y+.24,tw,.36,'box',color='white',fillcolor='white',fontsize=14,penwidth='0',margin='.01')
    s+='}'
    return job(key,title,s,'neato',note,files)

def sequence(key,title,participants,steps,note='',files=''):
    chunks=[steps[i:i+8] for i in range(0,len(steps),8)]
    for i,chunk in enumerate(chunks,1):
        sequence_sheet(key if i==1 else f'{key}_parte{i}',title+(f' parte {i} de {len(chunks)}' if len(chunks)>1 else ''),participants,chunk,note,files)

sequence('venta','Secuencia de registro de venta',
 ['Vendedor','Flutter POS','API Express','PostgreSQL','Socket.IO'],[
 (0,1,'Escanear o escribir código','call'),
 (1,2,'GET /api/v1/productos/barcode/:codigo','call'),
 (2,3,'Buscar producto en el ámbito de empresa y sucursal','call'),
 (3,2,'Producto, precio y stock','return'),
 (2,1,'Producto para el carrito','return'),
 (0,1,'Confirmar carrito y pago','call'),
 (1,2,'POST /api/v1/ventas (items, pagos)','call'),
 (2,3,'BEGIN; fijar contexto; bloquear caja y productos','call'),
 (2,3,'Validar stock y pago; insertar movimientos','call'),
 (3,3,'Triggers: stock, lotes y audit_outbox','call'),
 (2,3,'Guardar venta, ítems y pagos netos; COMMIT','call'),
 (2,1,'201: venta, número de recibo y vuelto','return'),
 (2,4,'Tras finish: emitir venta.nueva a sala empresa:sucursal','call'),
 (4,1,'venta.nueva: invalidar consultas y actualizar historial','call'),
 (1,0,'Mostrar confirmación y opción de recibo','return')],
 'Ruta de éxito; los errores de validación revierten la transacción. El evento real es venta.nueva. Flutter recibe el evento y vuelve a consultar ventas, productos e indicadores; no existe un evento stock_minimo.',
 'frontend/lib/features/pos/presentation/screens/pos_screen.dart; backend/src/modules/ventas/ventas.service.ts; backend/src/modules/ventas/ventas.controller.ts; backend/src/shared/middleware/business-context.middleware.ts; backend/src/database/migrations/005_stock_ledger.sql; backend/src/database/migrations/010_expiry_lots.sql')

sequence('prediccion','Secuencia de generación de predicciones',
 ['Administrador','Flutter /ai','API Express','Python FastAPI','PostgreSQL'],[
 (0,1,'Pulsar Ejecutar modelo','call'),
 (1,2,'POST /api/v1/ia/predicciones/ejecutar','call'),
 (2,3,'POST /predicciones/ejecutar + clave y ámbito','call'),
 (3,2,'200: tarea en segundo plano programada','return'),
 (2,1,'Confirmación de ejecución iniciada','return'),
 (3,4,'Consultar productos e historial de ventas','call'),
 (4,3,'Series de cantidades diarias','return'),
 (3,3,'Completar fechas; ajustar modelos; comparar MAPE','call'),
 (3,4,'Guardar horizontes 7/14/30 y sugerencias; COMMIT','call'),
 (1,2,'GET /api/v1/ia/predicciones/ al recargar','call'),
 (2,3,'GET /predicciones/ con ámbito autenticado','call'),
 (3,4,'Leer últimas predicciones vigentes','call'),
 (3,2,'Resultados agrupados por producto','return'),
 (2,1,'JSON para tarjetas de 7, 14 y 30 días','return')],
 'La acción de la pantalla procesa todos los productos activos en segundo plano. FastAPI lee y persiste en PostgreSQL. La consulta GET /predicciones/producto/{id} calcula en tiempo real; es una ruta distinta. La pantalla actual muestra tarjetas, no un gráfico.',
 'frontend/lib/features/ai/presentation/screens/ai_screen.dart; backend/src/modules/ia/ia.routes.ts; ia_service/app/api/predicciones.py; ia_service/app/database/connection.py; ia_service/app/services/forecasting_service.py')

sequence('mfa','Secuencia de inicio de sesión con TOTP',
 ['Usuario','Flutter Login','AuthService','PostgreSQL identidad'],[
 (0,1,'Ingresar usuario y contraseña','call'),
 (1,2,'POST /api/v1/auth/login','call'),
 (2,3,'Bloquear usuario y validar estado de cuenta','call'),
 (2,2,'Verificar contraseña; exigir segundo factor','call'),
 (2,3,'Crear auth_challenges: hash y expiración de 5 min','call'),
 (2,1,'mfaRequired y challengeToken','return'),
 (0,1,'Ingresar TOTP o código de recuperación','call'),
 (1,2,'POST /api/v1/auth/mfa/verify','call'),
 (2,3,'Verificar desafío, versión, intentos y uso previo','call'),
 (2,2,'Verificar TOTP; impedir reutilización','call'),
 (2,3,'Consumir desafío; crear auth_sessions; auditar','call'),
 (2,1,'Access token, refresh token y usuario','return'),
 (1,0,'Abrir módulo autorizado según rol','return')],
 'Flujo de una cuenta ya inscrita. La activación inicial se presenta en la lámina complementaria. La conexión de identidad usa la misma base minimarket_db con otro usuario PostgreSQL.',
 'backend/src/modules/auth/auth.service.ts; backend/src/modules/auth/auth.routes.ts; backend/src/shared/security/totp.ts; backend/src/database/migrations/002_security.sql')

sequence('mfa_alta','Secuencia de activación inicial del segundo factor',
 ['Usuario','Flutter Login','AuthService','Autenticador TOTP','PostgreSQL'],[
 (0,1,'Acceder con contraseña de cuenta sin MFA','call'),
 (1,2,'POST /api/v1/auth/login','call'),
 (2,4,'Guardar secreto cifrado en desafío temporal','call'),
 (2,1,'enrollmentRequired y otpauthUri','return'),
 (1,0,'Mostrar QR de inscripción','return'),
 (0,3,'Escanear QR en Google Authenticator o equivalente','call'),
 (3,0,'Generar código TOTP de seis dígitos','return'),
 (0,1,'Ingresar código actual','call'),
 (1,2,'POST /auth/mfa/verify con desafío y código','call'),
 (2,4,'Activar MFA; guardar secreto cifrado y 10 hashes de recuperación','call'),
 (2,4,'Consumir desafíos; crear sesión; auditar','call'),
 (2,1,'Tokens y diez códigos de recuperación','return'),
 (1,0,'Mostrar códigos para guardarlos de forma segura','return')],
 'Nunca insertar en la tesis un QR de inscripción ni códigos de recuperación reales. El secreto se cifra; los códigos de recuperación se almacenan como hashes.',
 'backend/src/modules/auth/auth.service.ts; frontend/lib/features/auth/presentation/widgets/mfa_panel.dart')

sequence('compra','Secuencia de recepción de compra',
 ['Administrador','Flutter Compras','API Express','PostgreSQL'],[
 (0,1,'Seleccionar compra APROBADA y completar lotes','call'),
 (1,2,'POST /api/v1/compras/:id/recibir','call'),
 (2,3,'BEGIN; ámbito de empresa y sucursal','call'),
 (2,3,'Bloquear compra y comprobar estado APROBADA','call'),
 (2,3,'Leer ítems ordenados y bloquear productos','call'),
 (2,3,'Actualizar costo promedio; insertar movimientos COMPRA','call'),
 (3,3,'Trigger apply_stock actualiza stock_actual','call'),
 (2,3,'Crear lotes con código y vencimiento','call'),
 (2,3,'Cambiar compra a CONFIRMADA; COMMIT','call'),
 (2,1,'200: compra recibida','return'),
 (1,0,'Mostrar estado actualizado','return')],
 'La transacción la establece businessContext. La recepción solo admite compras APROBADAS. También existe registro directo con estado CONFIRMADA.',
 'backend/src/modules/compras/compras.routes.ts; backend/src/shared/middleware/business-context.middleware.ts; backend/src/database/migrations/005_stock_ledger.sql; backend/src/database/migrations/007_purchase_lots.sql')

flow=header('TB')
for n,l,sh in [('start','Producto consultado','oval'),('query','Filtro opcional: stockBajo=true','box'),('sql','Incluir solo stock_actual <= stock_minimo','box'),('zero','¿Stock <= 0?','diamond'),('none','SIN_STOCK','box'),('min','¿Stock <= mínimo?','diamond'),('crit','CRITICO','box'),('twice','¿Stock <= 2 × mínimo?','diamond'),('low','BAJO','box'),('normal','NORMAL','box')]: flow+=node(n,l,sh)
flow+=edge('start','query',style='dashed')+edge('query','sql',style='dashed')+edge('start','zero','Clasificar estado')+edge('zero','none','Sí')+edge('zero','min','No')+edge('min','crit','Sí')+edge('min','twice','No')+edge('twice','low','Sí')+edge('twice','normal','No')
flow+='}'
job('alertas','Clasificación de existencias y filtro de stock',flow,note='El filtro stockBajo=true devuelve existencias menores o iguales al mínimo; BAJO y NORMAL corresponden a la clasificación general de Producto.estado_stock y no aparecen en ese subconjunto. No se implementa una tarea de alertas cada 30 minutos. El evento venta.nueva se documenta en la secuencia de venta.',files='backend/src/database/entities/producto.entity.ts; backend/src/modules/productos/productos.service.ts; backend/src/modules/productos/productos.controller.ts')

ia=header('TB',extra='ranksep="0.15", nodesep="0.25"')
for n,l,sh in [('start','Inicio por producto','oval'),('extract','Extraer hasta 365 días de ventas\ny completar fechas faltantes','box'),('length','¿Al menos 14 días?','diamond'),('prophet','Intentar Prophet\nsi está disponible','box'),('p_ok','¿Prophet exitoso?','diamond'),('arima1','Intentar ARIMA(1,1,1)','box'),('compare','Si ARIMA es válido:\nelegir menor MAPE\nSi falla: conservar Prophet','box'),('arima2','Intentar ARIMA(1,1,1)','box'),('a_ok','¿ARIMA exitoso?','diamond'),('media','Media móvil ponderada\nNaive cuando no hay datos','box'),('metrics','Resultado: horizontes 7, 14 y 30\nMAE, MAPE, RMSE y confianza','box'),('end','Guardar predicciones y evaluar recompra','oval')]: ia+=node(n,l,sh)
for a,b,l in [('start','extract',''),('extract','length',''),('length','prophet','Sí'),('length','media','No'),('prophet','p_ok',''),('p_ok','arima1','Sí'),('arima1','compare',''),('compare','metrics',''),('p_ok','arima2','No'),('arima2','a_ok',''),('a_ok','metrics','Sí'),('a_ok','media','No'),('media','metrics',''),('metrics','end','')]: ia+=edge(a,b,l)
job('ia','Flujo de selección del modelo predictivo',ia+'}',note='La comparación usa las métricas calculadas dentro del servicio; no equivale a una validación temporal externa. La escasez de datos activa modelos de respaldo.',files='ia_service/app/services/forecasting_service.py; ia_service/app/api/predicciones.py')

audit=header('TB',extra='ranksep="0.2"')+f'''
subgraph cluster_core {{label="Base comercial · minimarket_db";color="{BORDER}";
 op [label="Tablas operativas",shape=cylinder]; trigger [label="Triggers business_audit\nAFTER INSERT / UPDATE / DELETE"];
 fn [label="capture_business_audit()\nMetadatos aprobados"];
 outbox [label="audit_outbox\nEvento + ámbito + solicitud",shape=cylinder];
 op -> trigger -> fn -> outbox;
}}
worker [label="Worker\nLotes de hasta 100\nSKIP LOCKED\nReintento cada 5 s",shape=component];
subgraph cluster_audit {{label="Base separada · minimarket_audit";color="{BORDER}";
 append [label="audit_append()\nSecuencia y hash anterior"];
 events [label="audit_events\nSHA-256 + firma HMAC",shape=cylinder];
 deny [label="deny_audit_mutation()\nBloquea UPDATE / DELETE / TRUNCATE",shape=note,fillcolor="#F5F7FB"];
 append -> events; deny -> events [style=dashed,arrowhead=tee];
}}
reader [label="API de auditoría\nAUDITOR_GENERAL + desbloqueo TOTP",shape=component];
outbox -> worker [label="leer pendientes"]; worker -> append [label="cuenta escritora"];
worker -> outbox [label="marcar entregado_en",style=dashed];
events -> reader [label="cuenta solo lectura"];
}}
'''
job('auditoria','Arquitectura de auditoría mediante triggers',audit,note='La tabla auditoria del esquema inicial permanece como estructura heredada. La captura actual escribe audit_outbox y el worker entrega a audit_events. Los identificadores de audit_events no son FK entre bases.',files='backend/src/database/migrations/004_access_audit.sql; backend/src/database/migrations/006_outbox_integrity.sql; backend/src/database/audit-migrations/001_audit.sql; backend/src/modules/auditoria/worker.ts')

components=header('TB')+f'''
frontend [shape=component,label="Flutter\nRouter · Riverpod · Dio"];
api [shape=component,label="API Express\nAuth / ventas / compras / inventario\nProductos / usuarios / reportes"];
ws [shape=component,label="Socket.IO\nMismo servidor HTTP"];
ia [shape=component,label="FastAPI\nPredicciones / sugerencias"];
worker [shape=component,label="Worker de auditoría"];
core [shape=cylinder,label="PostgreSQL comercial\nTypeORM / SQLAlchemy"];
aud [shape=cylinder,label="PostgreSQL auditoría"];
disk [shape=folder,label="uploads/qr\nimg/productos · WebP"];
frontend -> api [label="REST /api/v1 · JSON"];
api -> ws [label="venta.nueva / venta.anulada"];
ws -> frontend [label="Socket.IO · sala autenticada"];
api -> ia [label="HTTP · X-Service-Key\ny cabeceras de ámbito"];
api -> core [label="SQL / transacciones"];
ia -> core [label="SQLAlchemy / RLS"];
core -> worker [label="audit_outbox"];
worker -> aud [label="audit_append"];
api -> aud [label="lector de eventos"];
api -> disk [label="carga de QR"];
}}
'''
job('componentes','Componentes e interfaces implementadas',components,note='Las conexiones representan llamadas presentes en el código. Socket.IO es un componente del backend, no un servidor Node independiente.',files='backend/src/main.ts; backend/src/modules/ia/ia.routes.ts; backend/src/modules/auditoria/worker.ts; frontend/lib/core/network/dio_client.dart')

deploy=header('TB')+f'''
browser [label="«device» Equipo cliente\nNavegador / Flutter Web",shape=box3d];
android [label="«device» Teléfono Android\nFlutter APK",shape=box3d];
subgraph cluster_host {{label="«executionEnvironment» Host con Docker Compose";color="{BLUE}";style=rounded;
 nginx [label="«container» nginx\nHTTP :80\nArchivos Flutter Web + proxy",shape=box3d];
 api [label="«container» backend\nNode.js :3001\nREST + Socket.IO",shape=box3d];
 ia [label="«container» ia_service\nFastAPI :8001",shape=box3d];
 worker [label="«container» audit_worker\nProceso Node.js",shape=box3d];
 core [label="«container» postgres\nminimarket_db\nVolumen postgres_data",shape=cylinder];
 aud [label="«container» audit_postgres\nminimarket_audit\nVolumen audit_data",shape=cylinder];
 redis [label="«container» redis\nRedis 7",shape=cylinder,style="filled,dashed"];
 minio [label="«container» minio\nDeclarado en Compose\nSin llamadas localizadas en src",shape=cylinder,style="filled,dashed",fillcolor="#F5F7FB"];
 disk [label="Volumen backend/uploads",shape=folder];
 nginx -> api [label="/api/v1 · /socket.io"];
 api -> ia [label="HTTP interno"];
 api -> core [label="comercial / identidad"];
 ia -> core [label="SQLAlchemy"];
 core -> worker [label="outbox"];worker -> aud [label="escritura"];
 api -> aud [label="lectura"];
 api -> redis [style=dashed,label="ping"];
 api -> disk [label="QR + fotos WebP"];
}}
browser -> nginx [label="HTTP"];android -> nginx [label="HTTP"];
}}
'''
job('despliegue','Despliegue definido en Docker Compose',deploy,note='Topología declarada en docker-compose.yml, no evidencia de servicios encendidos. Nginx actúa como proxy a un único backend; no se configura balanceo entre réplicas. MinIO está declarado sin uso localizado en el código. No hay configuración versionada de Render, Neon, Vercel, Cloudinary ni Upstash.',files='docker-compose.yml; nginx/nginx.conf; backend/src/main.ts; backend/src/modules/configuracion/configuracion.routes.ts')

st=header('LR')+node('inicio','','point',fillcolor=INK)+node('ok','COMPLETADA','box',style='rounded,filled')+node('no','ANULADA','box',style='rounded,filled')+node('fin','','doublecircle',width='.18',height='.18',fixedsize='true',fillcolor=INK)
st+=edge('inicio','ok','crearVenta()\nvalidaciones y COMMIT')+edge('ok','no','anular() · administrador\nmotivo + devolución de existencias')+edge('no','fin')
job('estados_venta','Máquina de estados de una venta',st+'}',note='Solo se modelan estados persistidos. El carrito no es un estado de la tabla ventas.',files='backend/src/database/migrations/001_initial_schema.sql; backend/src/modules/ventas/ventas.service.ts')
st=header('LR')+node('inicio','','point',fillcolor=INK)
for n in ['BORRADOR','APROBADA','CONFIRMADA']: st+=node(n,n,'box',style='rounded,filled')
st+=edge('inicio','BORRADOR','POST /compras\nestado BORRADOR')+edge('BORRADOR','APROBADA','POST /:id/aprobar')+edge('APROBADA','CONFIRMADA','POST /:id/recibir\nmovimientos y lotes')+edge('inicio','CONFIRMADA','POST /compras\nregistro directo')
st+=node('nota','ANULADA está permitido por CHECK SQL,\npero no se localizó una ruta de transición.','note',fillcolor='#F5F7FB')
job('estados_compra','Máquina de estados de una compra',st+'}',note='APROBADA fue añadido por migración 007. La declaración enum de Compra aún lista BORRADOR, CONFIRMADA y ANULADA; documentar esa diferencia.',files='backend/src/database/migrations/007_purchase_lots.sql; backend/src/modules/compras/compras.routes.ts; backend/src/database/entities/compra.entity.ts')

tree=header('LR',extra='splines=ortho')
for name,label in [('root','minimarket-system/'),('front','frontend/'),('flib','lib/\ncore · features'),('back','backend/'),('src','src/\nmodules · shared · config'),('database','src/database/\nentities · migrations\naudit-migrations'),('scripts','scripts/ y tests/'),('ia','ia_service/'),('app','app/\napi · services · database · scheduler'),('ops','nginx/ · docs/\ndocker-compose*.yml')]: tree+=node(name,label,'folder')
for a,b in [('root','front'),('front','flib'),('root','back'),('back','src'),('back','database'),('back','scripts'),('root','ia'),('ia','app'),('root','ops')]:tree+=edge(a,b,dir='none')
job('arbol','Árbol del repositorio implementado',tree+'}',files='frontend/lib; backend/src; backend/scripts; backend/tests; ia_service/app; nginx; docs')

def split_sql(body):
    parts=[]; begin=0; depth=0; quoted=False; i=0
    while i<len(body):
        ch=body[i]
        if ch=="'":
            if quoted and i+1<len(body) and body[i+1]=="'":i+=2;continue
            quoted=not quoted
        elif not quoted:
            if ch=='(':depth+=1
            elif ch==')':depth-=1
            elif ch==',' and depth==0:parts.append(body[begin:i].strip());begin=i+1
        i+=1
    parts.append(body[begin:].strip());return parts
def parens(src,start):
    depth=1;i=start;quoted=False
    while i<len(src):
        if src[i]=="'":
            if quoted and i+1<len(src) and src[i+1]=="'":i+=2;continue
            quoted=not quoted
        elif not quoted:
            if src[i]=='(':depth+=1
            elif src[i]==')':
                depth-=1
                if not depth:return src[start:i]
        i+=1
    raise ValueError('unclosed SQL')
schema={}
sqls=[]
for f in sorted((SYS/'backend/src/database/migrations').glob('*.sql'))+sorted((SYS/'backend/src/database/audit-migrations').glob('*.sql')):
    src=re.sub(r'--[^\n]*','',f.read_text(encoding='utf-8'));sqls.append(src)
    for m in re.finditer(r'CREATE TABLE\s+(?:IF NOT EXISTS\s+)?(\w+)\s*\(',src,re.I):
        name=m.group(1); t={'cols':{},'pk':[],'fk':[],'db':'audit' if 'audit-migrations' in str(f) else 'core'}
        for part in split_sql(parens(src,m.end())):
            col=re.match(r'^(\w+)\s+(uuid|serial|bigserial|integer|int|smallint|bigint|numeric(?:\([^)]*\))?|varchar(?:\([^)]*\))?|char(?:\([^)]*\))?|text|boolean|date|timestamptz|inet|jsonb)(?=\s|$)',part,re.I)
            if col:
                c,ty=col.group(1),col.group(2);t['cols'][c]=ty
                if re.search(r'PRIMARY KEY',part,re.I):t['pk'].append(c)
                fk=re.search(r'REFERENCES\s+(\w+)\s*\(([^)]+)\)',part,re.I)
                if fk:t['fk'].append(([c],fk.group(1),[x.strip() for x in fk.group(2).split(',')], 'NOT NULL' not in part.upper()))
            else:
                pk=re.search(r'PRIMARY KEY\s*\(([^)]+)\)',part,re.I)
                if pk:t['pk'] += [x.strip() for x in pk.group(1).split(',')]
                fk=re.search(r'FOREIGN KEY\s*\(([^)]+)\)\s*REFERENCES\s+(\w+)\s*\(([^)]+)\)',part,re.I)
                if fk:t['fk'].append(([x.strip() for x in fk.group(1).split(',')],fk.group(2),[x.strip() for x in fk.group(3).split(',')],False))
        schema[name]=t
for src in sqls:
    for m in re.finditer(r'ALTER TABLE\s+(\w+)\s+(.*?);',src,re.S|re.I):
        if m.group(1) not in schema:continue
        t=schema[m.group(1)]
        for part in split_sql(m.group(2)):
            col=re.match(r'ADD COLUMN\s+(\w+)\s+(\w+(?:\([^)]*\))?)',part,re.I)
            if col:t['cols'][col.group(1)]=col.group(2)
            fk=re.search(r'ADD (?:CONSTRAINT \w+ )?FOREIGN KEY\s*\(([^)]+)\)\s*REFERENCES\s+(\w+)\s*\(([^)]+)\)',part,re.I)
            if fk:t['fk'].append(([x.strip() for x in fk.group(1).split(',')],fk.group(2),[x.strip() for x in fk.group(3).split(',')],False))
tenant=['usuarios','categorias','proveedores','unidades_medida','productos','producto_variantes','descuentos','cajas','ventas','venta_items','pagos','compras','compra_items','movimientos_inventario','ajustes_inventario','predicciones_ia','sugerencias_recompra','configuracion_negocio']
for n in tenant:
    schema[n]['cols'].update(empresa_id='uuid',sucursal_id='uuid')
    schema[n]['fk'].append((['empresa_id','sucursal_id'],'sucursales',['empresa_id','id'],False))
for n in tenant:
    for cols,target,pc,opt in list(schema[n]['fk']):
        if len(cols)==1 and target in tenant:
            schema[n]['fk'].append((['empresa_id','sucursal_id']+cols,target,['empresa_id','sucursal_id','id'],opt))
for n in ['venta_items','compra_items','movimientos_inventario']:
    schema[n]['fk'].append((['empresa_id','sucursal_id','producto_id','variante_id'],'producto_variantes',['empresa_id','sucursal_id','producto_id','id'],True))

for table in schema.values():
    optional={cols[-1] for cols,_,_,opt in table['fk'] if opt}
    table['fk']=[(cols,target,pc,opt or cols[-1] in optional) for cols,target,pc,opt in table['fk']]

# Catálogo real exportado sin datos; si no existe se usa el lector de migraciones.
live=ROOT/'tmp_guia_imagenes/schema_live.json'
if live.exists():schema=json.loads(live.read_text(encoding='utf-8'))

def er_graph(names,full=True,scopes=True):
    s=header('TB',extra='layout=neato, overlap=true, splines=ortho, outputorder=edgesfirst') if full else header('TB',extra='splines=polyline, nodesep="0.2", ranksep="0.4"')
    positions={}; top=0; ncols=3 if len(names)>5 else 2
    if full:
        for k in range(0,len(names),ncols):
            row=names[k:k+ncols]; height=max(len(schema[n]['cols']) for n in row)*.31+1.1
            for i,n in enumerate(row): positions[n]=(i*7.5,top-height/2)
            top-=height+1.5
    for name in names:
        t=schema[name]; selected=t['cols'] if full else {k:v for k,v in t['cols'].items() if k in t['pk'] or k.endswith('_id')}
        if not full: selected=dict(list(selected.items())[:5])
        attrs=[]
        fkc={c for cols,_,_,_ in t['fk'] for c in cols}
        for c,ty in selected.items():
            key=' PK' if c in t['pk'] else ''
            if c in fkc:key+=' FK'
            attrs.append(f'{c}: {ty}{key}')
        position=f',pos="{positions[name][0]},{positions[name][1]}!",pin=true' if full else ''
        s+=f'{name} [shape=plain,fontsize=14{position},label={class_table(name,attrs,"table") }];\n'
    seen=set()
    for name in names:
        for cols,target,pc,opt in schema[name]['fk']:
            if target not in names or (not scopes and target=='sucursales') or (target,name,tuple(cols[-1:])) in seen:continue
            seen.add((target,name,tuple(cols[-1:])))
            s+=edge(target,name,'',dir='both',arrowtail='odottee' if opt else 'teetee',arrowhead='crowodot',arrowsize='.8')
    return s+'}'
summary_names=['empresas','sucursales','usuarios','productos','categorias','cajas','ventas','venta_items','pagos','compras','compra_items','proveedores','movimientos_inventario','lotes','predicciones_ia','sugerencias_recompra']
job('er_resumen','Modelo entidad relación resumido',er_graph(summary_names,False,False),note='Notación pata de cuervo. Se omiten en esta vista campos descriptivos y aristas de ámbito repetitivas; las láminas del anexo muestran todas las tablas y sus claves. La clave compuesta empresa/sucursal impide referencias cruzadas entre negocios.',files='backend/src/database/migrations/001_initial_schema.sql a 010_expiry_lots.sql')

groups=[('Ámbito y acceso',['empresas','sucursales','roles','permisos','rol_permisos','usuarios']),('Autenticación y sesiones',['usuarios','auth_challenges','auth_sessions','mfa_recovery_codes','refresh_tokens']),('Catálogo',['categorias','unidades_medida','proveedores','productos','producto_variantes','producto_precios','descuentos']),('Ventas y caja',['usuarios','cajas','ventas','venta_items','pagos','metodos_pago_habilitados']),('Compras y lotes',['proveedores','compras','compra_items','lotes','lote_consumos']),('Inventario',['productos','movimientos_inventario','ajustes_inventario','inventario_saldos_iniciales','lote_consumos']),('Predicciones y configuración',['productos','predicciones_ia','sugerencias_recompra','configuracion_negocio']),('Auditoría y migraciones',['usuarios','auditoria','audit_outbox','audit_events','schema_migrations'])]
covered=set()
expanded=[(title,names[k:k+2]) for title,names in groups for k in range(0,len(names),2)]
for i,(title,names) in enumerate(expanded,1):
    covered.update(names)
    job(f'er_completo_{i}',f'ER completo · {title} · {i}',er_graph(names,True,True),'neato',note='PK: clave primaria; FK: clave foránea. Círculo: cero; barra: uno; pata de cuervo: muchos. Las FK a tablas de otras láminas se detallan en el registro de relaciones. audit_events pertenece a una base separada. schema_migrations existe en ambas bases con igual estructura. Catálogo contrastado el 19 de octubre de 2026.')
assert covered==set(schema),(set(schema)-covered,covered-set(schema))
sequence('sesion','Renovación silenciosa de sesión',
 ['Flutter / Dio','API de identidad','PostgreSQL'],[
 (0,0,'JWT próximo a vencer o respuesta 401','call'),
 (0,0,'Compartir una sola renovación entre solicitudes','call'),
 (0,1,'POST /auth/refresh con token de renovación','call'),
 (1,2,'Verificar sesión, versión y hash del token','call'),
 (1,2,'Rotar hash y extender sesión renovable 7 días','call'),
 (1,0,'Nuevo JWT de 15 minutos y token de renovación','return'),
 (0,0,'Guardar tokens y reintentar solicitud una vez','call')],
 'Ruta de éxito. Un fallo de red conserva la sesión; un token de renovación rechazado pide volver a ingresar y conserva el carrito para la misma cuenta. Los plazos son configurables.',
 'frontend/lib/core/network/session_interceptor.dart; backend/src/modules/auth/auth.service.ts')
class_names=list(classes)
for i,k in enumerate(range(0,len(class_names),2),1):
    names=class_names[k:k+2]
    graph=fixed_header()
    for col,n in enumerate(names):
        attrs=[f'+ {a}{"?" if opt else ""}: {t}' for a,t,opt in classes[n]['attrs']]
        graph+=f'{n} [shape=plain,pos="{col*7},0!",pin=true,label={class_table(n,attrs)}];\n'
    graph+='}'
    job(f'clases_detalle_{i}',f'Clases del dominio detalle {i}',graph,'neato',note='Atributos declarados en las entidades TypeORM. Las asociaciones y multiplicidades se muestran en la vista general.',files='backend/src/database/entities/*.entity.ts')
(OUT/'schema.json').write_text(json.dumps(schema,ensure_ascii=False,indent=2),encoding='utf-8')
(OUT/'manifest.json').write_text(json.dumps(JOBS,ensure_ascii=False,indent=2),encoding='utf-8')
print(f'{len(JOBS)} diagramas DOT; {len(schema)} tablas; {len(classes)} clases TypeORM')
