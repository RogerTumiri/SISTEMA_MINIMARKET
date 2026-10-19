from __future__ import annotations

import re, json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
from docx import Document
from docx.shared import Inches, Pt, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_CELL_VERTICAL_ALIGNMENT
from docx.enum.section import WD_SECTION_START
from docx.oxml import OxmlElement
from docx.oxml.ns import qn

ROOT = Path(r'D:\app\03_PROYECTO_MINIMARKET')
SYS = ROOT / 'minimarket-system'
OUT = ROOT / 'Guia_Imagenes_Proyecto_de_Grado.docx'
WORK = ROOT / 'tmp_guia_imagenes'
WORK.mkdir(exist_ok=True)
BLUE = '#3B6FF0'; NAVY = '#1A3A8F'; INK = '#1A1F36'; MUTED = '#5A6478'; PALE = '#EBF0FE'; BG = '#F5F7FB'; BORDER = '#E2E8F0'; ACCENT = '#FF9A3C'
FONT = r'C:\Windows\Fonts\arial.ttf'; BOLD = r'C:\Windows\Fonts\arialbd.ttf'

def font(sz, bold=False): return ImageFont.truetype(BOLD if bold else FONT, sz)
def wrap(draw, text, f, maxw):
    words = text.split(); lines=[]; cur=''
    for w in words:
        test = (cur+' '+w).strip()
        if draw.textbbox((0,0),test,font=f)[2] <= maxw: cur=test
        else:
            if cur: lines.append(cur)
            cur=w
    if cur: lines.append(cur)
    return lines
def box(draw, xy, label, fill=PALE, stroke=BLUE, fsz=31):
    x1,y1,x2,y2=xy
    draw.rounded_rectangle(xy,radius=15,fill=fill,outline=stroke,width=3)
    f=font(fsz,True); lines=wrap(draw,label,f,x2-x1-34)
    lh=fsz+9; y=(y1+y2-len(lines)*lh)//2
    for ln in lines:
        tw=draw.textbbox((0,0),ln,font=f)[2]
        draw.text((x1+(x2-x1-tw)//2,y),ln,font=f,fill=INK); y+=lh
def arrow(draw,a,b):
    import math
    draw.line([a,b],fill=NAVY,width=4)
    ang=math.atan2(b[1]-a[1],b[0]-a[0]); L=17
    p1=(b[0]-L*math.cos(ang-.45),b[1]-L*math.sin(ang-.45))
    p2=(b[0]-L*math.cos(ang+.45),b[1]-L*math.sin(ang+.45))
    draw.polygon([b,p1,p2],fill=NAVY)
def make_flow(key,title,nodes,edges,cols=3,footer=''):
    W=2000; rows=(len(nodes)+cols-1)//cols; cellw=(W-160)//cols; cellh=215
    H=180+rows*cellh+100
    im=Image.new('RGB',(W,H),'white'); d=ImageDraw.Draw(im)
    d.text((80,50),title,font=font(49,True),fill=NAVY)
    d.line((80,120,W-80,120),fill=BORDER,width=3)
    rects=[]
    for i,n in enumerate(nodes):
        row=i//cols; col=i%cols
        x=80+col*cellw+20; y=160+row*cellh
        rect=(x,y,x+cellw-40,y+170); rects.append(rect)
        box(d,rect,n,fill=PALE if i%3 else BG,fsz=38)
    for a,b in edges:
        A=rects[a]; B=rects[b]
        ax=(A[0]+A[2])//2; ay=(A[1]+A[3])//2
        bx=(B[0]+B[2])//2; by=(B[1]+B[3])//2
        if abs(bx-ax)>abs(by-ay):
            start=(A[2] if bx>ax else A[0],ay); end=(B[0] if bx>ax else B[2],by)
        else:
            start=(ax,A[3] if by>ay else A[1]); end=(bx,B[1] if by>ay else B[3])
        arrow(d,start,end)
    d.text((80,H-65),footer or 'Fuente: implementación del repositorio del sistema',font=font(21),fill=MUTED)
    path=WORK/f'{key}.png'; im.save(path,dpi=(300,300)); return path

def source_mermaid(nodes,edges):
    def esc(s): return s.replace('"',"'")
    return 'flowchart LR\n'+ '\n'.join(f'  N{i}["{esc(n)}"]' for i,n in enumerate(nodes))+'\n'+'\n'.join(f'  N{a} --> N{b}' for a,b in edges)

diagrams=[]
manifest=json.loads((WORK/'diagramas_uml/manifest.json').read_text(encoding='utf-8'))
bykey={d['key']:d for d in manifest}
def add(key,title,section,priority,nodes,edges,cols,reason,files,status='[NUEVO]'):
    d=bykey[key]
    diagrams.append(dict(key=key,title=d['title'],section=section,priority=priority,path=d['path'],reason=d['note'],files=d['files'] or files,status=status,source=d['source']))

add('arquitectura','Arquitectura general multicapa','5.1.2.1 Arquitectura general del sistema','obligatoria',
    ['Flutter web y Android','API Node.js y Express','PostgreSQL comercial','PostgreSQL identidad','Redis para sesiones','FastAPI de predicción','Socket.IO por empresa y sucursal'],
    [(0,1),(1,2),(1,3),(1,4),(1,5),(1,6)],3,
    'Explica las capas y los límites de confianza de la solución implementada.',
    'frontend/lib/core/router/app_router.dart; backend/src/main.ts; backend/src/database/data-source.ts; backend/src/modules/ia/ia.routes.ts',
    '[REEMPLAZA A LA FIGURA N.º 11: distingue las conexiones comercial e identidad a una misma base, la auditoría separada, Socket.IO y las fotos locales]')
add('casos','Casos de uso por rol','5.1.2.2 Diagrama de casos de uso','obligatoria',
    ['Administrador: productos, compras, inventario y reportes','Vendedor: caja, punto de venta y recibo','Auditor general: consulta de auditoría','Acceso común: contraseña y TOTP'],
    [(3,0),(3,1),(3,2)],2,'Muestra permisos y funciones existentes por rol.',
    'frontend/lib/core/navigation/app_modules.dart; backend/src/main.ts; backend/src/modules/*/*.routes.ts',
    '[REEMPLAZA A LA FIGURA N.º 12: añade AUDITOR_GENERAL y ajusta las rutas reales]')
add('clases','Clases principales del dominio','5.1.2.3 Diagrama de clases del dominio','obligatoria',
    ['Usuario y Rol','Producto y Categoría','Proveedor y Compra','CompraItem y Lote','Caja, Venta y Pago','VentaItem y MovimientoInventario','Predicción y Sugerencia'],
    [(0,4),(1,2),(2,3),(1,5),(4,5),(1,6)],3,'Resume entidades y asociaciones de TypeORM; el ER anexo contiene todas las tablas.',
    'backend/src/database/entities/*.entity.ts; backend/src/database/migrations/001_initial_schema.sql',
    '[REEMPLAZA A LA FIGURA N.º 13: corrige atributos y asociaciones según las 15 entidades TypeORM; los lotes y la IA se detallan como tablas en el ER]')
add('venta','Registro de venta con código de barras','5.1.2.4 Secuencia de registro de venta','obligatoria',
    ['Vendedor escanea o escribe código','Flutter consulta GET /productos/barcode/:codigo','Carrito calcula importes y cobro','POST /ventas valida caja y pagos','Transacción inserta venta, ítems, pagos y movimientos','Respuesta con número de recibo','Socket.IO emite venta.nueva'],
    [(0,1),(1,2),(2,3),(3,4),(4,5),(5,6)],3,'Describe el flujo real de caja y persistencia.',
    'frontend/lib/features/pos/presentation/screens/pos_screen.dart; backend/src/modules/ventas/ventas.service.ts; backend/src/modules/ventas/ventas.controller.ts',
    '[REEMPLAZA A LA FIGURA N.º 14: aclara pago, movimientos y evento venta.nueva]')
add('prediccion','Generación de predicción de demanda','5.1.2.5 Secuencia de predicción de demanda','obligatoria',
    ['Administrador solicita predicción en /ai','Express valida rol y ámbito','Proxy /api/v1/ia envía clave y empresa','FastAPI consulta ventas en PostgreSQL','Preprocesa y aplica Prophet o ARIMA','Guarda predicciones y sugerencias','Flutter consulta resultados 7, 14 y 30 días'],
    [(0,1),(1,2),(2,3),(3,4),(4,5),(5,6)],3,'Muestra el límite entre API comercial y servicio de IA.',
    'backend/src/modules/ia/ia.routes.ts; ia_service/app/api/predicciones.py; ia_service/app/services/forecasting_service.py; frontend/lib/features/ai/presentation/screens/ai_screen.dart',
    '[REEMPLAZA A LA FIGURA N.º 15: representa proxy con clave y selección real del algoritmo]')
add('mfa','Inicio de sesión y activación TOTP','5.1.2.9 Diseño del segundo factor','obligatoria',
    ['Usuario envía usuario y contraseña','API valida contraseña y crea desafío de 5 minutos','Si no está inscrito: entrega URI para QR','Usuario registra TOTP en autenticador','POST /auth/mfa/verify valida código','Guarda secreto cifrado y diez códigos de recuperación','Crea sesión y entrega tokens'],
    [(0,1),(1,2),(2,3),(3,4),(4,5),(5,6)],3,'Documenta MFA obligatorio para todos los usuarios y la inscripción inicial.',
    'backend/src/modules/auth/auth.service.ts; backend/src/modules/auth/auth.routes.ts; frontend/lib/features/auth/presentation/widgets/mfa_panel.dart')
add('compra','Recepción de orden de compra','5.1.2.4 Secuencias de procesos comerciales','obligatoria',
    ['Administrador crea compra BORRADOR','POST /compras/:id/aprobar','Compra pasa a APROBADA','POST /compras/:id/recibir con lotes','Movimientos de COMPRA actualizan stock','Se crean lotes y pasa a CONFIRMADA'],
    [(0,1),(1,2),(2,3),(3,4),(4,5)],3,'Relaciona recepción física con kardex, lotes y existencias.',
    'backend/src/modules/compras/compras.routes.ts; backend/src/database/migrations/005_stock_ledger.sql; backend/src/database/migrations/007_purchase_lots.sql')
add('alertas','Consulta de stock mínimo y aviso de venta','5.1.2.4 Flujos de inventario','recomendada',
    ['Venta registra movimiento de inventario','Backend emite venta.nueva por Socket.IO','Interfaz actualiza datos comerciales','Consulta productos con stockBajo=true','Compara stock_actual con stock_minimo','Muestra estado crítico o bajo'],
    [(0,1),(1,2),(2,3),(3,4),(4,5)],3,'Representa el aviso sustentado por el código. [NO EXISTE EN EL SISTEMA] temporizador periódico de 30 minutos.',
    'backend/src/modules/ventas/ventas.controller.ts; backend/src/modules/productos/productos.service.ts; backend/src/shared/websocket/socket.server.ts')
add('ia','Proceso de pronóstico implementado','5.1.2.5 Diseño del módulo de IA','obligatoria',
    ['Extraer ventas por producto','Completar fechas faltantes','Si hay menos de 14 días: media móvil','Intentar Prophet','Comparar MAPE con ARIMA disponible','Fallback a ARIMA o media móvil','Persistir 7, 14 y 30 días con MAE, MAPE y RMSE'],
    [(0,1),(1,2),(1,3),(3,4),(4,5),(5,6),(2,6)],3,'Explica la comparación y los modelos de respaldo sin prometer entrenamiento siempre exitoso.',
    'ia_service/app/services/forecasting_service.py; ia_service/app/api/predicciones.py')
add('auditoria','Auditoría con captura y registro inmutable','5.1.2.10 Diseño de la auditoría','obligatoria',
    ['Tablas operativas con triggers','capture_business_audit','audit_outbox en base comercial','Worker de entrega','audit_events en base de auditoría','Cadena hash y firma','Triggers prohíben UPDATE, DELETE y TRUNCATE'],
    [(0,1),(1,2),(2,3),(3,4),(4,5),(4,6)],3,'Distingue el flujo actual de la tabla auditoria heredada del esquema inicial.',
    'backend/src/database/migrations/004_access_audit.sql; backend/src/database/audit-migrations/001_audit.sql; backend/src/modules/auditoria/worker.ts')
add('componentes','Componentes e interfaces','5.1.2.7 Diagrama de componentes','obligatoria',
    ['Flutter: módulos de negocio','Express: REST /api/v1','Socket.IO: eventos de sucursal','FastAPI: /predicciones y /sugerencias','PostgreSQL: comercial e identidad','Base de auditoría','Redis: soporte de sesiones'],
    [(0,1),(0,2),(1,3),(1,4),(1,5),(1,6)],3,'Relaciona módulos desplegables y protocolos.',
    'backend/src/main.ts; backend/src/modules/ia/ia.routes.ts; ia_service/app/main.py; frontend/lib/core/router/app_router.dart',
    '[REEMPLAZA A LA FIGURA N.º 16: muestra separación de bases, Socket.IO y el proxy de IA]')
add('despliegue','Topología de despliegue verificable','5.1.2.8 Diagrama de despliegue','obligatoria',
    ['Cliente web Flutter','Aplicación Android Flutter','Servidor HTTP Node.js','Servicio Python FastAPI','PostgreSQL comercial e identidad','Base de auditoría','Redis opcional'],
    [(0,2),(1,2),(2,3),(2,4),(2,5),(2,6)],3,'Muestra servicios configurados sin asignar proveedor de nube no verificado.',
    'minimarket-system/docker-compose.yml; minimarket-system/docker-compose.staging.yml; backend/src/main.ts; backend/src/database/data-source.ts',
    '[REEMPLAZA A LA FIGURA N.º 17: Render, Neon, Vercel y Upstash no se confirman en archivos de despliegue]')
add('estados_venta','Estados de venta','5.1.2.4 Estados comerciales','recomendada',
    ['Registrar venta','COMPLETADA','Administrador anula con motivo','ANULADA'],[(0,1),(1,2),(2,3)],2,
    'Delimita las transiciones realmente admitidas para ventas.',
    'backend/src/database/migrations/001_initial_schema.sql; backend/src/modules/ventas/ventas.routes.ts')
add('estados_compra','Estados de compra','5.1.2.4 Estados comerciales','recomendada',
    ['Crear BORRADOR','Aprobar APROBADA','Recibir CONFIRMADA','Registro directo CONFIRMADA'],[(0,1),(1,2),(0,3)],2,
    'Documenta aprobación y recepción, además del registro directo heredado.',
    'backend/src/database/migrations/007_purchase_lots.sql; backend/src/modules/compras/compras.routes.ts')
add('arbol','Estructura del repositorio','4.3.2.3 Fase de implementación','recomendada',
    ['minimarket-system','frontend/lib: Flutter','backend/src: Express y TypeORM','ia_service/app: FastAPI','backend/src/database/migrations','docs y docker-compose'],
    [(0,1),(0,2),(0,3),(2,4),(0,5)],3,'Ubica el código que sustenta las figuras y la implementación.',
    'minimarket-system/frontend; minimarket-system/backend; minimarket-system/ia_service; minimarket-system/docs')

add('er_resumen','Modelo de datos resumido','5.1.2.6 Diseño de la base de datos','obligatoria',
    ['Empresa y sucursal','Usuarios, roles y segundo factor','Productos, categorías y proveedores','Compras, lotes y movimientos','Ventas, pagos y caja','Predicciones y recompra','Audit outbox y audit events'],
    [(0,1),(0,2),(2,3),(2,4),(2,5),(1,6),(3,6),(4,6)],3,
    'Expone los grupos del modelo; todas las tablas, PK y FK aparecen en las láminas ER del anexo.',
    'backend/src/database/migrations/001_initial_schema.sql a 010_expiry_lots.sql; backend/src/database/audit-migrations/001_audit.sql')

def sql_tables():
    sqlfiles=sorted((SYS/'backend/src/database/migrations').glob('*.sql')) + sorted((SYS/'backend/src/database/audit-migrations').glob('*.sql'))
    tables={}
    for path in sqlfiles:
        src=path.read_text(encoding='utf-8')
        for m in re.finditer(r'CREATE TABLE\s+(?:IF NOT EXISTS\s+)?([a-z_]+)\s*\(',src,re.I):
            name=m.group(1); pos=m.end(); depth=1; end=pos
            while end<len(src) and depth:
                if src[end]=='(': depth+=1
                elif src[end]==')': depth-=1
                end+=1
            body=src[pos:end-1]
            cols=[]; fks=[]; pks=[]
            for line in re.split(r',\s*\n|,\s*(?=[a-z_]+\s+(?:uuid|integer|serial|text|varchar|char|boolean|bigint|numeric|timestamptz|date|smallint|inet|jsonb))',body):
                line=' '.join(line.strip().split())
                if not line or line.startswith('--'): continue
                cm=re.match(r'([a-z_]+)\s+',line,re.I)
                if cm and not line.upper().startswith(('PRIMARY KEY','FOREIGN KEY','UNIQUE','CHECK','CONSTRAINT')):
                    col=cm.group(1)
                    if col not in cols: cols.append(col)
                    if 'PRIMARY KEY' in line.upper(): pks.append(col)
                    fk=re.search(r'REFERENCES\s+([a-z_]+)\s*\(([a-z_]+)\)',line,re.I)
                    if fk: fks.append((col,fk.group(1),fk.group(2)))
                elif line.upper().startswith('PRIMARY KEY'):
                    pk=re.search(r'PRIMARY KEY\s*\(([^)]+)\)',line,re.I)
                    if pk: pks += [x.strip() for x in pk.group(1).split(',')]
                elif line.upper().startswith('FOREIGN KEY'):
                    fk=re.search(r'FOREIGN KEY\s*\(([^)]+)\)\s*REFERENCES\s+([a-z_]+)\s*\(([^)]+)\)',line,re.I)
                    if fk: fks.append((fk.group(1),fk.group(2),fk.group(3)))
            tables[name]={'cols':cols,'pks':pks,'fks':fks,'source':path.name}
    tenant=['usuarios','categorias','proveedores','unidades_medida','productos','producto_variantes','descuentos','cajas','ventas','venta_items','pagos','compras','compra_items','movimientos_inventario','ajustes_inventario','predicciones_ia','sugerencias_recompra','configuracion_negocio']
    for name in tenant:
        if name in tables:
            for col in ('empresa_id','sucursal_id'):
                if col not in tables[name]['cols']: tables[name]['cols'].append(col)
            tables[name]['fks'].append(('empresa_id,sucursal_id','sucursales','empresa_id,id'))
    for name in ('compras',):
        pass
    if 'compra_items' in tables:
        for col in ('lote_codigo','fecha_vencimiento'):
            if col not in tables['compra_items']['cols']: tables['compra_items']['cols'].append(col)
    if 'lotes' in tables:
        for col in ('saldo_inicial_estimado','cantidad_disponible'):
            if col not in tables['lotes']['cols']: tables['lotes']['cols'].append(col)
    return tables

tables=sql_tables()
def er_sheet(part, subset):
    W=2000; rows=(len(subset)+1)//2; H=170+rows*500+85
    im=Image.new('RGB',(W,H),'white'); d=ImageDraw.Draw(im)
    d.text((70,42),f'Modelo entidad relación completo · lámina {part}',font=font(48,True),fill=NAVY)
    d.line((70,112,W-70,112),fill=BORDER,width=3)
    for i,name in enumerate(subset):
        col=i%2; row=i//2; x=70+col*960; y=160+row*500
        d.rounded_rectangle((x,y,x+890,y+455),radius=14,fill='white',outline=BLUE,width=3)
        d.rounded_rectangle((x,y,x+890,y+66),radius=14,fill=NAVY)
        d.rectangle((x,y+35,x+890,y+66),fill=NAVY)
        d.text((x+20,y+13),name,font=font(34,True),fill='white')
        t=tables[name]; items=[]
        for pk in t['pks']: items.append('PK  '+pk)
        for colname,parent,pcol in t['fks']: items.append('FK  '+colname+' → '+parent+'.'+pcol)
        if not items: items=['Sin clave foránea declarada']
        if len(items)>9: items=items[:9]+[f'+ {len(items)-9} relaciones adicionales en SQL']
        yy=y+82
        for item in items:
            for ln in wrap(d,item,font(34),840):
                d.text((x+22,yy),ln,font=font(34),fill=INK); yy+=42
        remaining=[c for c in t['cols'] if c not in t['pks'] and not any(c==f[0] for f in t['fks'])]
        if remaining and yy<y+385:
            d.text((x+22,y+405),'Otros campos: '+', '.join(remaining[:4]),font=font(23),fill=MUTED)
    d.text((70,H-58),'PK = clave primaria · FK = clave foránea · ámbito multiempresa aplicado por migración 003',font=font(20),fill=MUTED)
    path=WORK/f'er_completo_{part}.png'; im.save(path,dpi=(300,300)); return path

ordered_names=sorted(tables)
er_paths=[er_sheet(i+1,ordered_names[i:i+4]) for i in range(0,len(ordered_names),4)]

screens=[]
def screen(title,section,route,role,data,steps,visible,why,platform='Web de escritorio, 1440 × 900; recortar al área funcional',status='[NUEVO]',sensitive='Ocultar contraseñas, tokens, correos reales y datos personales.    '):
    screens.append(dict(title=title,section=section,route=route,role=role,data=data,steps=steps,visible=visible,why=why,platform=platform,status=status,sensitive=sensitive))

CO='Empresa de prueba creada; usar Jumbo o Líder solo si fueron cargadas en la base de datos.'
screen('Inicio de sesión web','5.1.3.2 Infraestructura base y autenticación','/login','Sin sesión; '+CO,'Usuario administrador de prueba con TOTP configurado.','1. Abrir la URL web. 2. Esperar /login. 3. Capturar formulario vacío.','Logotipo o título, usuario, contraseña y botón de ingreso.','Evidencia la entrada al sistema y la autenticación por credenciales.',status='[YA ESTÁ: FIGURA N.º 19, recapturar solo si cambió la interfaz]')
screen('Inicio de sesión móvil','5.1.3.2 Infraestructura base y autenticación','/login en Android','Sin sesión; '+CO,'Aplicación Android instalada.','1. Abrir la aplicación. 2. Esperar la vista de acceso. 3. Capturar en vertical.','Campos completos sin contenido sensible y navegación móvil.','Muestra la adaptación móvil.',platform='Android, 1080 × 2400; recortar barra de estado si contiene datos privados',status='[YA ESTÁ: FIGURA N.º 19]')
screen('Verificación del segundo factor','5.1.3.2 Infraestructura base y autenticación','/login, panel MFA','Administrador; '+CO,'Cuenta ya inscrita en TOTP.','1. Ingresar usuario y contraseña. 2. Esperar el panel MFA. 3. Capturar antes de escribir el código.','Solicitud del código TOTP y opción de recuperación.','Evidencia el segundo paso obligatorio de acceso.')
screen('Activación de TOTP mediante QR','5.1.3.2 Infraestructura base y autenticación','/login, panel MFA de inscripción','Administrador nuevo; '+CO,'Cuenta sin mfa_enabled.','1. Acceder con contraseña de la cuenta nueva. 2. Mostrar inscripción. 3. Sustituir el QR real por una muestra ficticia en la captura.','Texto de inscripción y posición del QR; nunca el secreto real.','Demuestra el alta inicial del segundo factor.',sensitive='Difuminar por completo QR, URI otpauth, secreto y código TOTP.')
screen('Códigos de recuperación','5.1.3.2 Infraestructura base y autenticación','/login, confirmación MFA inicial','Administrador nuevo; '+CO,'Inscripción TOTP finalizada con cuenta de prueba.','1. Completar activación. 2. Capturar la vista de códigos. 3. Tapar íntegramente cada código.','Cantidad y propósito de códigos; ninguno legible.','Demuestra el mecanismo de recuperación de MFA.',sensitive='Ocultar todos los códigos; nunca reutilizar códigos expuestos.')
screen('Dashboard principal','5.1.3.9 Dashboard analítico y reportes','/dashboard','Administrador; '+CO,'Ventas y productos de prueba recientes.','1. Iniciar sesión. 2. Abrir Inicio. 3. Esperar carga de indicadores.','Indicadores, gráficos o tarjetas efectivamente visibles.','Demuestra síntesis operativa.')
screen('Punto de venta con carrito','5.1.3.4 Punto de venta','/pos','Vendedor; '+CO,'Caja abierta; tres productos de prueba con existencias.','1. Abrir Vender. 2. Agregar tres productos. 3. Capturar antes de cobrar.','Carrito, cantidades, total y selector de pago.','Demuestra la historia de usuario de venta.',status='[YA ESTÁ: FIGURA N.º 21; recapturar si cambió la interfaz]')
screen('Lectura de código de barras web','5.1.3.4 Punto de venta','/pos, campo Escanear código de barras','Vendedor; '+CO,'Producto con código de barras conocido.','1. Abrir Vender. 2. Enfocar campo de código. 3. Escanear o escribir. 4. Capturar resultado.','Campo de lectura y producto agregado al carrito.','Demuestra búsqueda por código en escritorio.')
screen('Lectura de código de barras móvil','5.1.3.4 Punto de venta','/pos, botón Escanear con cámara','Vendedor; '+CO,'Producto de prueba con código imprimible.','1. Abrir Vender en Android. 2. Tocar cámara. 3. Encuadrar código de prueba.','Marco de lectura; evitar otros códigos personales.','Demuestra uso de cámara móvil.',platform='Android, 1080 × 2400; recortar a lector y contexto')
screen('Cobro en efectivo y cambio','5.1.3.4 Punto de venta','/pos, cobro EFECTIVO','Vendedor; '+CO,'Caja abierta, venta de tres productos; monto entregado superior al total.','1. Preparar carrito. 2. Seleccionar Efectivo. 3. Ingresar monto recibido. 4. Capturar antes de confirmar.','Total, monto recibido y cambio calculado.','Evidencia cálculo de cambio.')
screen('Cobro mediante QR','5.1.3.4 Punto de venta','/pos, cobro QR','Vendedor; '+CO,'QR del negocio de prueba cargado en Configuración.','1. Preparar carrito. 2. Seleccionar QR. 3. Mostrar la imagen del QR de prueba.','Importe y bloque de QR.','Evidencia método QR configurado por imagen.',sensitive='Ocultar QR bancario real, cuentas, referencias y datos de pago.')
screen('Apertura de caja','5.1.3.4 Punto de venta','/pos, diálogo de apertura','Vendedor; '+CO,'Ninguna caja abierta; monto inicial ficticio.','1. Abrir Vender. 2. Elegir Abrir caja. 3. Escribir monto inicial.','Monto de apertura y confirmación.','Evidencia control de turno.')
screen('Cierre y cuadre de caja','5.1.3.4 Punto de venta','/pos, diálogo de cierre','Vendedor; '+CO,'Caja abierta con ventas de prueba.','1. Abrir opciones de caja. 2. Elegir Cerrar. 3. Ingresar efectivo contado.','Esperado, contado y diferencia si la interfaz los muestra.','Evidencia conciliación de caja.')
screen('Gestión de productos','5.1.3.3 Productos y categorías','/products','Administrador; '+CO,'Cinco productos de prueba, distintas categorías.','1. Abrir Productos. 2. Filtrar o buscar. 3. Capturar listado.','Foto o marcador, nombre, precio, stock, acciones y paginación disponibles.','Evidencia administración del catálogo.',status='[YA ESTÁ: FIGURA N.º 20]')
screen('Formulario de producto con foto','5.1.3.3 Productos y categorías','/products/new','Administrador; '+CO,'Categoría, proveedor y unidad de medida disponibles.','1. Abrir Productos. 2. Elegir Nuevo. 3. Usar valores ficticios.','Código de barras, precios, stock y clasificación.','Evidencia alta de producto.')
screen('Categorías','5.1.3.3 Productos y categorías','/products, gestión de categorías','Administrador; '+CO,'Dos categorías de prueba.','1. Abrir Productos. 2. Acceder a categorías. 3. Capturar lista o diálogo.','Nombres y controles de edición.','Evidencia clasificación de productos.')
screen('Inventario con indicadores de estado','5.1.3.5 Control de inventario','/products y /inventory','Administrador; '+CO,'Producto bajo mínimo y otro sin stock.','1. Abrir Productos para ver estados. 2. Abrir Inventario para movimientos. 3. Capturar vistas relacionadas.','Estado de stock en Productos y movimientos en Inventario.','Cubre módulo citado sin figura efectiva en la tesis; la vista /inventory actual contiene Movimientos y Vencimientos.')
screen('Kardex de un producto','5.1.3.5 Control de inventario','/products/:id/kardex mediante detalle de producto','Administrador; '+CO,'Producto con compra, venta y ajuste de prueba.','1. Abrir Productos. 2. Seleccionar producto. 3. Abrir kardex si la interfaz lo ofrece.','Fecha, tipo, cantidad y saldo.','Demuestra trazabilidad de existencias.')
screen('Ajuste de stock','5.1.3.5 Control de inventario','/inventory, Nuevo ajuste','Administrador; '+CO,'Producto de prueba con conteo físico distinto.','1. Abrir Inventario. 2. Elegir Nuevo ajuste. 3. Completar motivo y cantidad.','Producto, tipo, cantidad y motivo.','Evidencia corrección controlada de existencias.')
screen('Alertas de vencimiento','5.1.3.5 Control de inventario','/inventory, pestaña Vencimientos','Administrador; '+CO,'Lote de prueba próximo a vencer.','1. Abrir Inventario. 2. Elegir Vencimientos. 3. Esperar lista.','Producto, lote y fecha.','Evidencia alerta implementada de vencimientos; la alerta de stock mínimo se verifica en el listado de productos.')
screen('Proveedores','5.1.3.6 Proveedores y compras','/purchases, gestión de proveedores','Administrador; '+CO,'Proveedor de prueba.','1. Abrir Compras. 2. Abrir control de proveedores. 3. Capturar lista o diálogo.','Nombre, contacto y opciones.','Evidencia gestión de abastecimiento.')
screen('Órdenes de compra','5.1.3.6 Proveedores y compras','/purchases','Administrador; '+CO,'Compra BORRADOR con proveedor y dos ítems.','1. Abrir Compras. 2. Revisar listado. 3. Capturar orden de prueba.','Proveedor, ítems, importe y estado.','Evidencia registro de compras.',status='[YA ESTÁ: FIGURA N.º 22; recapturar si cambió la interfaz]')
screen('Recepción de compra','5.1.3.6 Proveedores y compras','/purchases, diálogo de recepción','Administrador; '+CO,'Compra APROBADA con lotes de prueba.','1. Abrir Compras. 2. Seleccionar compra aprobada. 3. Elegir Recibir.','Lotes, cantidades y fechas de vencimiento.','Evidencia transición de compra y actualización del inventario.')
screen('Predicciones de demanda 7, 14 y 30 días','5.1.3.7 Microservicio de IA','/ai, pestaña Predicciones','Administrador; '+CO,'Producto con historial suficiente y predicción ejecutada.','1. Abrir Predicción de demanda. 2. Ejecutar modelo si hace falta. 3. Esperar resultados.','Tarjetas de 7, 14 y 30 días, algoritmo y confianza.','Evidencia predicciones visibles. [NO EXISTE EN EL SISTEMA] gráfico de predicción en esta pantalla.')
screen('Sugerencias de recompra','5.1.3.8 Sugerencias de recompra','/ai, pestaña Sugerencias','Administrador; '+CO,'Sugerencia PENDIENTE generada.','1. Abrir IA. 2. Seleccionar Sugerencias. 3. Mostrar acciones.','Cantidad sugerida, proveedor, Aprobar y Rechazar.','Evidencia decisión de recompra; la aprobación admite cantidad_aprobada.')
screen('Reportes y exportación','5.1.3.9 Dashboard analítico y reportes','/reports','Administrador; '+CO,'Ventas de prueba en rango de fechas.','1. Abrir Reportes. 2. Elegir rango. 3. Mostrar botones PDF y Excel.','Tabla, filtros y acciones de exportación.','Evidencia generación de informes.')
screen('Reporte exportado en PDF','5.1.4.2 Pruebas funcionales','/api/v1/reportes/ventas/export-pdf','Administrador; '+CO,'Rango con ventas ficticias.','1. Abrir Reportes. 2. Exportar PDF. 3. Abrir archivo. 4. Capturar primera página.','Título, período y totales legibles.','Prueba resultado del endpoint PDF.')
screen('Reporte exportado en Excel','5.1.4.2 Pruebas funcionales','/api/v1/reportes/ventas/export-excel','Administrador; '+CO,'Rango con ventas ficticias.','1. Abrir Reportes. 2. Exportar Excel. 3. Abrir archivo. 4. Capturar hoja principal.','Encabezados y filas de datos.','Prueba resultado del endpoint Excel.')
screen('Panel de auditoría','5.1.3.11 Auditoría y seguridad','/auditoria','AUDITOR_GENERAL; empresa de prueba con acceso de auditor.','Eventos de prueba generados por ventas y cambios de productos.','1. Entrar con auditor y TOTP. 2. Abrir panel. 3. Filtrar eventos.','Eventos, estado de cadena y control de verificación.','Evidencia consulta exclusiva de auditoría.')
screen('Gestión de usuarios y roles','5.1.3.2 Infraestructura base y autenticación','/users','Administrador; '+CO,'Administrador y vendedor de prueba.','1. Abrir Usuarios. 2. Mostrar lista. 3. Capturar roles.','Usuarios ficticios, rol y estado activo.','Evidencia control de acceso por rol.')
screen('Documentación Swagger de la API','5.1.3.2 Infraestructura base y autenticación','/api/docs','Sin sesión de Flutter; servidor de prueba.','API levantada localmente.','1. Abrir URL de API. 2. Ir a /api/docs. 3. Capturar grupos de endpoints.','Título Swagger y grupos reales.','Evidencia contrato HTTP publicado.')
screen('Recibo PDF de venta','5.1.3.4 Punto de venta','/api/v1/ventas/:id/recibo?format=pdf','Vendedor; '+CO,'Venta de prueba completada.','1. Terminar venta. 2. Elegir Imprimir recibo. 3. Capturar PDF.','Número, ítems, total y forma de pago.','Evidencia comprobante descargable.')

for d in manifest:
    if d['key'] not in {x['key'] for x in diagrams} and not d['key'].startswith(('er_completo','clases_detalle')):
        parent=d['key'].split('_parte')[0]
        base=next((x for x in diagrams if x['key']==parent),None)
        section=base['section'] if base else '5.1.2.9 Diseño de autenticación y sesiones'
        diagrams.append(dict(key=d['key'],title=d['title'],section=section,priority='obligatoria',path=d['path'],reason=d['note'],files=d['files'],status='[NUEVO]',source=d['source']))
diagrams.sort(key=lambda d: (tuple(int(n) for n in re.match(r'[\d.]+',d['section']).group().strip('.').split('.')),d['key']))
tables=json.loads((WORK/'diagramas_uml/schema.json').read_text(encoding='utf-8'))
er_jobs=[d for d in manifest if d['key'].startswith('er_completo')]
er_paths=[d['path'] for d in er_jobs]
class_jobs=[d for d in manifest if d['key'].startswith('clases_detalle')]

screens=[s for s in screens if s['title'] not in ('Categorías','Kardex de un producto')]

evidence=[]
def ev(title,section,where,data,steps,visible,why,status='[NUEVO]'):
    evidence.append(dict(title=title,section=section,route=where,role='Evidencia técnica; usar entorno de prueba',data=data,steps=steps,visible=visible,why=why,
        platform='Escritorio 1440 × 900; recortar a resultado y comando o consulta',status=status,sensitive='Ocultar secretos, URL de conexión, tokens, correos reales, IP privadas y credenciales.'))
ev('Cobertura de pruebas Node','5.1.4.1 Pruebas unitarias del backend','backend: npm run test:coverage','Dependencias instaladas y base de prueba segura.','1. Abrir terminal en backend. 2. Ejecutar npm run test:coverage. 3. Capturar salida final.','Cantidad de pruebas y cobertura de Node test runner.','El script usa node --experimental-test-coverage; no se debe titular cobertura de Jest.')
ev('Ejecución de colección Postman','5.1.4.2 Pruebas funcionales','Postman, colección del proyecto si existe','Colección y entorno de prueba creados por el tesista.','1. Importar colección. 2. Ejecutar Runner. 3. Capturar resumen y tiempos.','Total de solicitudes, aprobadas, fallidas y tiempos.','[NO EXISTE EN EL SISTEMA] colección Postman versionada; esta evidencia requiere crearla y ejecutarla.',status='[PENDIENTE DE PRODUCIR]')
ev('Resultado de prueba de rendimiento','5.1.4.3 Pruebas de rendimiento','Herramienta de carga elegida y documentada','Servidor de prueba aislado y carga definida.','1. Definir usuarios y duración. 2. Ejecutar prueba. 3. Exportar resultados.','Concurrencia, latencia p95, errores y fecha.','[NO EXISTE EN EL SISTEMA] reporte de rendimiento versionado; documentar la ejecución real.',status='[PENDIENTE DE PRODUCIR]')
ev('Estructura del repositorio en GitHub','4.3.2.3 Fase de implementación','Repositorio remoto GitHub, si está publicado','Acceso al repositorio y rama usada en la entrega.','1. Abrir repositorio. 2. Mostrar árbol principal. 3. Capturar ruta y rama.','frontend, backend e ia_service.','Demuestra organización del código; sustituye la figura 23 solo si la captura quedó desactualizada.',status='[YA ESTÁ: FIGURA N.º 23]')
ev('Historial de commits','4.3.2.3 Fase de implementación','GitHub o git log local','Historial real de la rama de trabajo.','1. Abrir Commits o ejecutar git log. 2. Capturar fechas y mensajes.','Secuencia temporal de commits sin datos privados.','Evidencia trazabilidad del desarrollo.')
ev('Tablero Kanban','4.3.2.1 Desarrollo Kanban','Tablero real del equipo, si existe','Tablero actualizado.','1. Abrir tablero. 2. Mostrar columnas y tareas. 3. Capturar estado.','Columnas, tarjetas y fecha de corte.','El documento tiene figuras 7 y 18; una nueva captura requiere tablero real, no simulado.',status='[YA ESTÁ: FIGURAS N.º 7 Y 18; verificar vigencia]')
ev('Estado de servicios de nube','5.1.4.2 Pruebas funcionales','Panel del proveedor efectivamente usado','Despliegue real con credenciales propias.','1. Abrir panel de cada servicio usado. 2. Capturar nombre y estado. 3. Tapar URL privada y secretos.','Servicio en ejecución y fecha.','[NO EXISTE EN EL SISTEMA] evidencia de Render, Neon y Vercel; usar esos paneles solo si se contrataron y configuraron.',status='[PENDIENTE DE VERIFICAR]')
ev('Consulta de auditoría en SQL','5.1.4.2 Pruebas funcionales','pgAdmin o DBeaver: audit_events y audit_outbox','Eventos ficticios generados en entorno de prueba.','1. Conectar con cuenta lectora. 2. Consultar audit_events. 3. Consultar audit_outbox pendientes.','Secuencia, acción, recurso y estado de entrega.','La tabla auditoria inicial no describe el flujo actual; la prueba debe consultar audit_events.')

def set_cell_shading(cell,fill):
    tcPr=cell._tc.get_or_add_tcPr(); shd=OxmlElement('w:shd'); shd.set(qn('w:fill'),fill.lstrip('#')); tcPr.append(shd)
def set_cell_border(cell,color='D9D9D9'):
    tcPr=cell._tc.get_or_add_tcPr(); borders=OxmlElement('w:tcBorders')
    for edge in ('top','left','bottom','right'):
        e=OxmlElement('w:'+edge); e.set(qn('w:val'),'single'); e.set(qn('w:sz'),'4'); e.set(qn('w:color'),color); borders.append(e)
    tcPr.append(borders)
def style_table(table,widths=None):
    table.alignment=WD_TABLE_ALIGNMENT.CENTER; table.autofit=False
    for i,row in enumerate(table.rows):
        for j,c in enumerate(row.cells):
            c.vertical_alignment=WD_CELL_VERTICAL_ALIGNMENT.CENTER
            set_cell_border(c)
            if i==0: set_cell_shading(c,NAVY)
            elif i%2==0: set_cell_shading(c,'F5F7FB')
            if widths and j<len(widths): c.width=Inches(widths[j])
            for p in c.paragraphs:
                p.paragraph_format.space_after=Pt(0)
                for run in p.runs:
                    run.font.name='Arial'; run.font.size=Pt(8)
                    if i==0: run.font.bold=True; run.font.color.rgb=RGBColor(255,255,255)
    for row in table.rows:
        for c in row.cells:
            tcMar=OxmlElement('w:tcMar')
            for edge in ('top','left','bottom','right'):
                e=OxmlElement('w:'+edge); e.set(qn('w:w'),'95'); e.set(qn('w:type'),'dxa'); tcMar.append(e)
            c._tc.get_or_add_tcPr().append(tcMar)

doc=Document()
sec=doc.sections[0]; sec.page_height=Inches(11.69); sec.page_width=Inches(8.27)
sec.top_margin=Inches(.72); sec.bottom_margin=Inches(.7); sec.left_margin=Inches(.72); sec.right_margin=Inches(.72)
styles=doc.styles
styles['Normal'].font.name='Arial'; styles['Normal'].font.size=Pt(9.2); styles['Normal'].font.color.rgb=RGBColor(26,31,54)
styles['Normal'].paragraph_format.space_after=Pt(5)
for nm,sz in [('Title',21),('Heading 1',15),('Heading 2',12),('Heading 3',10)]:
    st=styles[nm]; st.font.name='Arial'; st.font.size=Pt(sz); st.font.bold=True; st.font.color.rgb=RGBColor(0,0,0)
    st.paragraph_format.space_before=Pt(15 if nm!='Title' else 0); st.paragraph_format.space_after=Pt(7)
styles['Subtitle'].font.name='Arial'; styles['Subtitle'].font.size=Pt(11); styles['Subtitle'].font.color.rgb=RGBColor(0,0,0); styles['Subtitle'].font.italic=False
styles['Caption'].font.name='Arial'; styles['Caption'].font.size=Pt(9); styles['Caption'].font.color.rgb=RGBColor(0,0,0)
for nm in ('Title','Subtitle'):
    ppr=styles[nm]._element.pPr
    if ppr is not None:
        for b in ppr.findall(qn('w:pBdr')): ppr.remove(b)

doc.add_paragraph('Guía de imágenes del proyecto de grado',style='Title')
doc.add_paragraph('Sistema web móvil con modelos predictivos de demanda para la gestión de inventarios y ventas de minimarkets de El Alto',style='Normal')
doc.add_paragraph('Caso Jumbo y Líder · Guía de diagramas, capturas y evidencias',style='Normal')
doc.add_paragraph('Octubre de 2026',style='Normal')
doc.add_paragraph('Esta guía indica qué figuras conviene incorporar al proyecto, dónde ubicarlas y qué función verificable muestran. Los diagramas se basan en el repositorio entregado. Las fichas de captura explican cómo producir evidencia con datos de prueba y cómo proteger información sensible.')
doc.add_paragraph('Paleta de las imágenes: azul principal #3B6FF0, azul oscuro #1A3A8F, texto #1A1F36, gris #5A6478, fondo #F5F7FB y acento naranja #FF9A3C. Se toma de frontend/lib/core/theme/app_theme.dart. Las láminas tienen fondo blanco y 3200 px de ancho. Las secuencias y los esquemas extensos se dividen en partes para facilitar la lectura en A4.')
doc.add_heading('Índice de contenido',1)
for line in ['1. Tabla resumen de figuras','2. Diagramas basados en el código','3. Guía de capturas de pantalla','4. Evidencia técnica','5. Ubicación y control de figuras existentes','6. Verificación final','Anexo A. Modelo entidad relación completo','Anexo B. Código fuente de diagramas']:
    doc.add_paragraph(line,style='Normal')
doc.add_page_break()

doc.add_heading('1. Tabla resumen de figuras',1)
rows=[]
for d in diagrams:
    rows.append((d['section'],d['title'],'Diagrama',d['priority'],d))
for s in screens:
    rows.append((s['section'],s['title'],'Captura', 'obligatoria' if s['status'].startswith('[YA') else 'recomendada',s))
for e in evidence:
    rows.append((e['section'],e['title'],'Captura técnica','recomendada',e))
rows.append(('Anexos','Modelo entidad relación completo','Diagrama','obligatoria',None))
def keyrow(r):
    m=re.match(r'(\d+)\.(\d+)(?:\.(\d+))?(?:\.(\d+))?',r[0])
    return tuple(int(x) if x else 0 for x in m.groups()) if m else (99,0,0,0)
rows.sort(key=keyrow)
existing=[
 (1,'Ubicación geográfica de Minimarket','2.1 Ubicación'),
 (2,'Organigrama Minimarket','2.2 Organigrama'),
 (3,'Aprendizaje automático y predicción de demanda','3.3 Aprendizaje automático'),
 (4,'Arquitectura de software','3.4 Arquitectura cliente servidor'),
 (5,'Patrón MVC','3.5 Patrón MVC'),
 (6,'Arquitectura multiempresa','3.6 Arquitectura multiempresa'),
 (7,'Tablero Kanban','3.9 Metodología Kanban'),
 (8,'Metodología Kanban','4.3.2 Desarrollo Kanban'),
 (9,'Fase de análisis y diseño','4.3.2.2 Análisis y diseño'),
 (10,'Fase de implementación','4.3.2.3 Implementación'),
 (11,'Arquitectura multicapa','5.1.2.1 Arquitectura'),
 (12,'Casos de uso','5.1.2.2 Casos de uso'),
 (13,'Clases del dominio','5.1.2.3 Clases'),
 (14,'Secuencia de venta','5.1.2.4 Secuencia de venta'),
 (15,'Secuencia de predicción','5.1.2.5 Secuencia de predicción'),
 (16,'Componentes','5.1.2.7 Componentes'),
 (17,'Despliegue','5.1.2.8 Despliegue'),
 (18,'Estado de tablero Kanban','5.1.3.1 Kanban'),
 (19,'Inicio de sesión web y móvil','5.1.3.2 Autenticación'),
 (20,'Gestión de productos','5.1.3.3 Productos'),
 (21,'Punto de venta','5.1.3.4 Venta'),
 (22,'Órdenes de compra','5.1.3.6 Compras'),
 (23,'Repositorio de GitHub','5.1.3.10 Repositorio')]
summary=[(s,t,typ,prio,str(i)) for i,(s,t,typ,prio,obj) in enumerate(rows,24)]
summary += [(s,t,'Diagrama' if 3<=n<=17 else 'Captura','obligatoria' if 11<=n<=17 else 'recomendada',str(n)) for n,t,s in existing]
summary.append(('1.4.1 Descripción del problema','Resultados de encuestas del Anexo D','Captura','recomendada','D'))
summary.sort(key=keyrow)
tbl=doc.add_table(rows=1,cols=6)
for i,h in enumerate(['N.º','Título','Tipo','Sección','Cap.','Prioridad']): tbl.rows[0].cells[i].text=h
header_pr=tbl.rows[0]._tr.get_or_add_trPr(); repeat=OxmlElement('w:tblHeader'); repeat.set(qn('w:val'),'true'); header_pr.append(repeat)
for section,title,typ,priority,num in summary:
    c=tbl.add_row().cells
    chapter='Anexo' if section=='Anexos' else 'I' if section.startswith('1') else 'II' if section.startswith('2') else 'III' if section.startswith('3') else 'IV' if section.startswith('4') else 'V'
    for j,val in enumerate([num,title,typ,section,chapter,priority]): c[j].text=val
style_table(tbl,[.55,1.9,.7,1.8,.45,1.0])
doc.add_paragraph('Numeración propuesta desde la figura 24. Al insertar o reemplazar imágenes en la tesis, actualizar el índice de figuras y renumerar las leyendas del documento principal.')

def new_page(landscape=False):
    sec=doc.add_section(WD_SECTION_START.NEW_PAGE)
    sec.page_width=Inches(11.69 if landscape else 8.27); sec.page_height=Inches(8.27 if landscape else 11.69)
    sec.top_margin=sec.bottom_margin=Inches(.45);sec.left_margin=sec.right_margin=Inches(.55)
    return sec

def diagram_page(d,info=True):
    w,h=Image.open(d['path']).size
    landscape=w/h>1.3
    sec=new_page(landscape)
    if info and d is diagrams[0]:doc.add_heading('2 Diagramas basados en el código',1)
    doc.add_heading(d['title'].replace('·',''),2)
    maxw=(sec.page_width-sec.left_margin-sec.right_margin)/914400
    maxh=5.3 if landscape else 8.2
    width=min(maxw,maxh*w/h)
    svg=Path(bykey[d['key']]['svg']).read_text(encoding='utf-8')
    natural=float(re.search(r'<svg width="([\d.]+)pt',svg).group(1))/72
    width=min(width,natural*.9)
    p=doc.add_paragraph();p.alignment=WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_after=Pt(2)
    p.add_run().add_picture(str(d['path']),width=Inches(width))
    number=next((i for i,r in enumerate(rows,24) if r[4] is d),None)
    doc.add_paragraph(('Figura '+str(number)+'. ' if number else 'Lámina '+d['key']+'. ')+d['title']+'. Fuente: elaboración a partir del código implementado.',style='Caption')
    if info:
        doc.add_paragraph('Ubicación: '+d['section']+'. '+d['reason'])
        doc.add_paragraph('Control: '+d['status'])
        doc.add_paragraph('Archivos: '+d['files'])
    else:doc.add_paragraph(d['note'])

for d in diagrams:diagram_page(d)
new_page()

def add_ficha(item,idx):
    doc.add_heading(f'Figura propuesta {idx}. {item["title"]}',2)
    fields=[('Sección y frase acompañada',item['section']+' — «'+item['why']+'»'),('Por qué va ahí',item['why']),('Pantalla o ruta exacta',item['route']),('Rol y empresa',item['role']),('Datos previos',item['data']),('Pasos',item['steps']),('Elementos visibles',item['visible']),('Ocultar o difuminar',item['sensitive']),('Plataforma, tamaño y recorte',item['platform']),('Pie de figura',f'Figura {idx}. {item["title"]}. Fuente: captura del sistema en entorno de prueba.'),('Control',item['status'])]
    for label,value in fields:
        p=doc.add_paragraph(); p.add_run(label+': ').bold=True; p.add_run(value)
    tab=doc.add_table(rows=1,cols=1)
    cell=tab.cell(0,0); cell.text='Pegar captura aquí'; cell.vertical_alignment=WD_CELL_VERTICAL_ALIGNMENT.CENTER
    tab.rows[0].height=Inches(2.5); set_cell_border(cell,'9CA3AF')
    for p in cell.paragraphs: p.alignment=WD_ALIGN_PARAGRAPH.CENTER
    doc.add_paragraph('')

doc.add_heading('3. Guía de capturas de pantalla',1)
doc.add_paragraph('Tomar las capturas en un entorno de prueba. Las empresas Jumbo y Líder no aparecen creadas en las migraciones: usar esos nombres únicamente si se registraron en la instancia real. El rol AUDITOR_GENERAL sí existe en la migración de seguridad.')
for j,s in enumerate(screens):
    if j: doc.add_page_break()
    add_ficha(s,next(i for i,r in enumerate(rows,24) if r[4] is s))
doc.add_heading('Pantallas solicitadas sin vista propia',2)
for line in [
    '[NO EXISTE EN EL SISTEMA] una pantalla Flutter independiente para administrar categorías. Sí existen endpoints /categorias y selector de categoría en /products/new.',
    '[NO EXISTE EN EL SISTEMA] una vista Flutter de kardex. Sí existe GET /productos/:id/kardex; puede documentarse con Swagger o Postman como evidencia API.',
    '[NO EXISTE EN EL SISTEMA] un gráfico de predicción en /ai; se muestran valores de 7, 14 y 30 días.',
    '[NO EXISTE EN EL SISTEMA] un botón separado Modificar sugerencia; la aprobación envía cantidad_aprobada, que puede diferir de la sugerida.',
    '[NO EXISTE EN EL SISTEMA] una pantalla exclusiva de alertas de stock mínimo; el estado se consulta en productos y los vencimientos en /inventory.'
]: doc.add_paragraph(line)

doc.add_page_break(); doc.add_heading('4. Evidencia técnica',1)
for j,e in enumerate(evidence):
    if j: doc.add_page_break()
    add_ficha(e,next(i for i,r in enumerate(rows,24) if r[4] is e))

doc.add_page_break(); doc.add_heading('5. Ubicación y control de figuras existentes',1)
doc.add_paragraph('Las figuras 1 a 10 pertenecen a contexto institucional, teoría y metodología; conservarlas si sus fuentes y derechos de uso están documentados. Las figuras 11 a 17 son diagramas de diseño: revisar las sustituciones indicadas en cada ficha. La figura 18 y las 19 a 23 son evidencias de tablero e implementación: conservar o recapturar según la versión actual. La tesis menciona «Figura 5.17 – Módulo de control de inventario» en texto normal sin una figura insertada en 5.1.3.5.')
doc.add_paragraph('En 1.4.1, seleccionar una de las gráficas de encuesta del Anexo D y citarla con muestra, pregunta y fuente. Las figuras 1 y 2 ya cubren 2.1 y 2.2; las figuras 3 a 7 cubren el apoyo conceptual del capítulo III.')
doc.add_paragraph('Ubicación recomendada: 5.1.2 para diagramas de diseño; 5.1.3 para capturas funcionales; 5.1.4 para pruebas; Anexo A para todas las tablas y relaciones. En el capítulo III se pueden conservar gráficos de apoyo conceptual sin presentar allí diagramas de implementación como si fueran teoría.')
doc.add_paragraph('Inconsistencias a corregir en la tesis: figura de despliegue con proveedores no confirmados; esquema de auditoría inicial frente al flujo audit_outbox → audit_events; existencia del rol AUDITOR_GENERAL; pantalla de inventario citada sin imagen; gráfico de IA citado sin vista gráfica; colección Postman y reporte de rendimiento sin archivos de evidencia localizados.')

doc.add_page_break(); doc.add_heading('6. Verificación final',1)
checks=[
    'Diagramas contrastados con backend/src/main.ts, rutas por módulo y frontend/lib/core/router/app_router.dart.',
    'Modelo de datos contrastado con migraciones 001 a 012 y audit-migrations/001_audit.sql. Las láminas del anexo incluyen todas las tablas CREATE TABLE detectadas y sus PK/FK declaradas.',
    'MFA contrastado con auth.service.ts, auth.routes.ts, mfa_panel.dart y migración 002_security.sql.',
    'Compra, venta y stock contrastados con compras.routes.ts, ventas.service.ts y migración 005_stock_ledger.sql.',
    'Pronóstico contrastado con forecasting_service.py: Prophet, ARIMA, media móvil y Naive como respaldo; comparación por MAPE cuando ambos modelos están disponibles.',
    'Auditoría contrastada con 004_access_audit.sql, 001_audit.sql y worker.ts.',
    '[NO EXISTE EN EL SISTEMA] Cloudinary y archivos de despliegue que identifiquen Render, Neon, Vercel o Upstash.',
    '[NO EXISTE EN EL SISTEMA] tarea de stock mínimo cada 30 minutos, gráfico Flutter de predicción, vista de kardex y pantalla de mantenimiento de categorías.',
    '[NO EXISTE EN EL SISTEMA] colección Postman y reporte de rendimiento guardados en este repositorio.',
    'Ocultar QR TOTP, secretos MFA, códigos de recuperación, contraseñas, tokens, correos reales, cuentas bancarias, URL de conexión y datos personales en toda captura.'
]
for c in checks: doc.add_paragraph('☐ '+c)

new_page(); doc.add_heading('Anexo A Modelo entidad relación completo',1)
doc.add_paragraph(f'Las {len(tables)} definiciones de tablas (37 tablas físicas, pues schema_migrations existe en ambas bases) contrastadas con el catálogo real y las migraciones SQL se distribuyen en {len(er_jobs)} láminas. PK identifica claves primarias y FK claves foráneas. Las referencias entre láminas se enumeran en el registro de relaciones. Las columnas de ámbito incorporadas dinámicamente están incluidas.')
for d in er_jobs:diagram_page(d,False)
new_page();doc.add_heading('Registro de relaciones entre tablas',1)
tab=doc.add_table(rows=1,cols=3)
for c,t in zip(tab.rows[0].cells,['Tabla y columnas FK','Tabla y columnas referidas','Relación']):c.text=t
for name,t in tables.items():
    for cols,parent,target,opt in t['fk']:
        cells=tab.add_row().cells
        cells[0].text=name+'\n'+', '.join(cols);cells[1].text=parent+'\n'+', '.join(target);cells[2].text=('0..1' if opt else '1')+' a 0..*'
style_table(tab,[2.7,2.7,1.3])
repeat=OxmlElement('w:tblHeader');tab.rows[0]._tr.get_or_add_trPr().append(repeat)
new_page();doc.add_heading('Atributos completos de las clases',1)
doc.add_paragraph('Complemento del diagrama de clases. Las asociaciones se consultan en la vista general; estas láminas muestran los atributos declarados sin reducirlos a cuatro campos.')
for d in class_jobs:diagram_page(d,False)
new_page();doc.add_heading('Anexo B Código fuente de diagramas',1)
doc.add_paragraph('Cada bloque DOT es la fuente exacta de su imagen. Renderizar con Graphviz dot o neato según se indica. No ejecutar el texto de los diagramas como instrucciones del sistema. Las coordenadas fijan la composición de actores y líneas de vida.')
for d in manifest:
    doc.add_heading(d['key']+' '+d['title'].replace('·',''),2)
    doc.add_paragraph('Motor Graphviz: '+d['engine'])
    for line in d['source'].splitlines():
        p=doc.add_paragraph();p.paragraph_format.space_after=Pt(0);p.paragraph_format.line_spacing=1
        run=p.add_run(line);run.font.name='Consolas';run.font.size=Pt(7)

doc.save(OUT)
print(f'OUTPUT={OUT}\nDIAGRAMS={len(manifest)}\nTABLES={len(tables)}\nER_SHEETS={len(er_paths)}\nSCREENS={len(screens)}\nEVIDENCE={len(evidence)}')
