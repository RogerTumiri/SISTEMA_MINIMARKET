# Diagramas del proyecto de grado

La guía Word contiene 55 láminas Graphviz, sus fuentes exactas, 30 fichas de capturas y 8 de evidencia técnica. Los diagramas usan la paleta del sistema y notación UML (actores, clases y secuencias) y pata de cuervo para relaciones de datos.

El esquema se contrastó mediante consultas de sólo lectura al catálogo de PostgreSQL: 37 tablas físicas, 36 definiciones, pues schema_migrations existe en ambas bases. El archivo esquema-verificado.json contiene exclusivamente estructura, sin filas comerciales ni credenciales.

Las fuentes DOT de las imágenes están en fuentes/. Usar neato para casos de uso, secuencias, láminas er_completo y clases_detalle; dot para las demás. Ejemplo: neato -Tpng fuentes/venta.dot -o venta.png.

Las herramientas conservan las rutas del entorno de elaboración en D:\app\03_PROYECTO_MINIMARKET y el runtime de documentos. Orden: export_diagram_schema.cjs (lectura de catálogo, conexión local por .env), diagrams_actualizados.py, render_graphviz.cjs y build_guide.py. Ajustar las rutas ROOT/SYS/runtime para otro equipo. El anexo B de Word permite regenerar cada figura con Graphviz sin estas herramientas.

Validación: exportación con Microsoft Word e inspección de las láminas renderizadas. Las fichas de captura son instrucciones para obtener evidencia real; no son capturas inventadas. Las láminas grandes se dividen para impresión A4.
