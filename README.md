<a href="https://netec.com">
  <img src="https://static.wixstatic.com/media/96edd2_934dddb3230b4b16b1d1c56c51143738~mv2.png" alt="Logo de Netec" width="300"/>
</a>

# PostgreSQL Avanzado

## Plataforma de laboratorios

Te damos la bienvenida a la **plataforma de laboratorios** del curso **PostgreSQL Avanzado**. Aquí podrás explorar diferentes tecnologías a través de prácticas guiadas. ¡Desarrolla tus habilidades y lleva tus conocimientos al siguiente nivel!

## Lista de laboratorios

Cada uno de estos laboratorios está diseñado para ofrecerte una experiencia práctica. Haz clic en los enlaces para comenzar.

### Capítulo 1. Arquitectura y Configuración del Servidor

#### [Práctica 1.1. Instalación del Entorno PostgreSQL sobre Debian 13 (MV-Docker)](Capitulo01/Practica1-1/README.md)

  - **Descripción**: Construir el entorno Debian 13 con PostgreSQL 18 en Docker, verificar autenticación y comprobar persistencia de datos.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 1.2. Explorando la Arquitectura Interna de PostgreSQL](Capitulo01/Practica1-2/README.md)

  - **Descripción**: Identificar procesos del servidor, relacionar conexiones con backends y observar actividad y mantenimiento.

  - ⏱️ **Duración estimada**: 35 min.

#### [Práctica 1.3. Análisis de Configuración y Memoria](Capitulo01/Practica1-3/README.md)

  - **Descripción**: Comparar ordenaciones en disco y memoria, distinguir parámetros y aplicar cambios por recarga y reinicio.

  - ⏱️ **Duración estimada**: 35 min.

#### [Práctica 1.4. Explorando PGDATA y WAL](Capitulo01/Practica1-4/README.md)

  - **Descripción**: Localizar archivos internos, medir generación de WAL y observar FSM y Visibility Map.

  - ⏱️ **Duración estimada**: 30 min.

#### [Práctica 1.5. Diseño de una Base de Datos Empresarial](Capitulo01/Practica1-5/README.md)

  - **Descripción**: Implementar un modelo relacional empresarial, validar restricciones y preparar tablespaces con volúmenes persistentes.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 1.6. Grandes Volúmenes de Información](Capitulo01/Practica1-6/README.md)

  - **Descripción**: Generar un millón de filas, comparar poda de particiones y evaluar índices mediante planes y mediciones reales.

  - ⏱️ **Duración estimada**: 30 min.

### Capítulo 2. Administración Avanzada y Alta Disponibilidad

#### [Práctica 2.1. Análisis de concurrencia y niveles de aislamiento](Capitulo02/Practica2-1/README.md)

  - **Descripción**: Identificar el efecto de MVCC sobre lecturas concurrentes, reproducir lecturas en READ COMMITTED y REPEATABLE READ, y detectar un bloqueo y su sesión responsable.

  - ⏱️ **Duración estimada**: 30 min.

#### [Práctica 2.2. Monitoreo de Bloqueos y Mantenimiento Preventivo](Capitulo02/Practica2-2/README.md)

  - **Descripción**: Monitorear bloqueos, distinguir VACUUM, ANALYZE y VACUUM FULL, medir filas obsoletas e identificar parámetros de autovacuum.

  - ⏱️ **Duración estimada**: 30 min.

#### [Práctica 2.3. Administración de Índices y Optimización de Acceso a Datos](Capitulo02/Practica2-3/README.md)

  - **Descripción**: Crear índices para filtros y rangos, comparar planes con EXPLAIN (ANALYZE, BUFFERS) y explicar sus costos de lectura, escritura y mantenimiento.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 2.4. Implementación de Respaldos con pg_basebackup](Capitulo02/Practica2-4/README.md)

  - **Descripción**: Crear una copia física base del clúster en formato plano y tar, verificar su integridad y diferenciarla de la copia lógica y del PITR completo.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 2.5. Configuración de pgBackRest](Capitulo02/Practica2-5/README.md)

  - **Descripción**: Reconocer los componentes de una stanza y un repositorio, diseñar la configuración mínima de un respaldo empresarial y verificar comandos sin alterar el clúster base.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 2.6. Administración de Respaldos con Barman](Capitulo02/Practica2-6/README.md)

  - **Descripción**: Explicar el papel del servidor central de respaldos, preparar un inventario de instancias y parámetros, y ejecutar validaciones de Barman cuando esté instalado.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 2.7. Simulación de recuperación ante desastres](Capitulo02/Practica2-7/README.md)

  - **Descripción**: Definir RPO y RTO en un escenario de interrupción, ejecutar una restauración lógica aislada y diseñar un simulacro físico con PITR.

  - ⏱️ **Duración estimada**: 60 min.

### Capítulo 3. Análisis de I/O, estadísticas y optimización de PostgreSQL

#### [Práctica 3.1. Monitoreo de Actividad y Rendimiento de Disco](Capitulo03/Practica3-1/README.md)

  - **Descripción**: Medir lecturas físicas y aciertos de caché de una tabla, interpretar contadores acumulados de I/O y relacionar el acceso a disco con decisiones de optimización.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 3.2. Análisis de Estadísticas con ANALYZE](Capitulo03/Practica3-2/README.md)

  - **Descripción**: Observar estimaciones de filas antes y después de recopilar estadísticas, inspeccionar pg_stats y pg_stat_user_tables, y justificar cuándo ejecutar ANALYZE.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 3.3. Comparación de Planes de Ejecución](Capitulo03/Practica3-3/README.md)

  - **Descripción**: Comparar accesos secuenciales e indexados, medir costos, tiempos, filas y buffers, y justificar una optimización basada en evidencias.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 3.4. Optimización de Parámetros para Cargas OLTP](Capitulo03/Practica3-4/README.md)

  - **Descripción**: Evaluar el efecto de synchronous_commit y statement_timeout en transacciones cortas y comparar latencias y throughput, documentando el riesgo de durabilidad.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 3.5. Optimización de Parámetros para Cargas OLAP](Capitulo03/Practica3-5/README.md)

  - **Descripción**: Medir planes de agregación y ordenación con distintos valores de work_mem, identificar ordenaciones en disco y explicar los límites del paralelismo.

  - ⏱️ **Duración estimada**: 45 min.

### Capítulo 4. WAL, replicación y alta disponibilidad de PostgreSQL

#### [Práctica 4.1. Archivado WAL y durabilidad](Capitulo04/Practica4-1/README.md)

  - **Descripción**: Comprobar el funcionamiento del WAL y diseñar un archivado seguro.

  - ⏱️ **Duración estimada**: 25 min.

#### [Práctica 4.2. Replicación física con streaming](Capitulo04/Practica4-2/README.md)

  - **Descripción**: Reconocer el primario y preparar una réplica física sin alterar el clúster del curso.

  - ⏱️ **Duración estimada**: 35 min.

#### [Práctica 4.3. Replicación lógica](Capitulo04/Practica4-3/README.md)

  - **Descripción**: Definir una publicación lógica de datos comerciales y evaluar su alcance.

  - ⏱️ **Duración estimada**: 35 min.

#### [Práctica 4.4. Recuperación a un punto en el tiempo (PITR)](Capitulo04/Practica4-4/README.md)

  - **Descripción**: Planificar una recuperación histórica a partir de un respaldo base y WAL archivados.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 4.5. Patroni y prevención de split-brain](Capitulo04/Practica4-5/README.md)

  - **Descripción**: Comprender el liderazgo, el quórum y la promoción segura de un standby.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 4.6. Configuración e implementación de PgBouncer](Capitulo04/Practica4-6/README.md)

  - **Descripción**: Evaluar cómo el pooling reduce la presión de conexiones de las aplicaciones.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 4.7. HAProxy: enrutamiento por rol](Capitulo04/Practica4-7/README.md)

  - **Descripción**: Diseñar un endpoint estable para escrituras y verificar el rol del destino.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 4.8. Arquitectura empresarial de alta disponibilidad](Capitulo04/Practica4-8/README.md)

  - **Descripción**: Integrar replicación, Patroni, HAProxy, PgBouncer y respaldos en un simulacro.

  - ⏱️ **Duración estimada**: 50 min.


### Capítulo 5. Programación en PL/pgSQL y Automatización

#### [Práctica 5.1. Desarrollo de Functions y Procedures en PL/pgSQL](Capitulo05/Practica5-1/README.md)

  - **Descripción**: Desarrollar functions y procedures en PL/pgSQL aplicados al ciclo de pedidos de la empresa, conservando los datos del capítulo 4.

  - ⏱️ **Duración estimada**: 50 min.

#### [Práctica 5.2. Manejo de Excepciones, Cursores y Procesamiento de Datos](Capitulo05/Practica5-2/README.md)

  - **Descripción**: Aplicar manejo de excepciones, cursores y procesamiento de datos al ciclo de pedidos de la empresa.

  - ⏱️ **Duración estimada**: 50 min.

#### [Práctica 5.3. Implementación de Triggers y Auditoría Automática](Capitulo05/Practica5-3/README.md)

  - **Descripción**: Implementar triggers y auditoría automática sobre el ciclo de pedidos de la empresa.

  - ⏱️ **Duración estimada**: 50 min.

#### [Práctica 5.4. Control de cambios mediante Event Triggers](Capitulo05/Practica5-4/README.md)

  - **Descripción**: Controlar cambios estructurales mediante event triggers en la base del curso.

  - ⏱️ **Duración estimada**: 45 min.

#### [Práctica 5.5. Implementación de Vistas y Vistas Materializadas para Reportes](Capitulo05/Practica5-5/README.md)

  - **Descripción**: Implementar vistas y vistas materializadas para generar reportes reproducibles del ciclo de pedidos.

  - ⏱️ **Duración estimada**: 60 min.

### Capítulo 6. Optimización de Consultas

#### [Práctica 6.1. Análisis de Planes de Ejecución con EXPLAIN ANALYZE](Capitulo06/Practica6-1/README.md)

  - **Descripción**: Interpretar costos, cardinalidad, tiempos y buffers de los planes de ejecución para detectar cuellos de botella.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 6.2. Optimización mediante estrategias de escaneo y Join](Capitulo06/Practica6-2/README.md)

  - **Descripción**: Comparar estrategias de escaneo y algoritmos de JOIN según la selectividad, los índices y los recursos disponibles.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 6.3. Implementación de índices especializados GIN y GIST](Capitulo06/Practica6-3/README.md)

  - **Descripción**: Implementar índices GIN y GiST y medir su efecto en búsquedas complejas.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 6.4. Optimización de consultas análiticas y reportes](Capitulo06/Practica6-4/README.md)

  - **Descripción**: Construir reportes con CTE y funciones de ventana y contrastar su rendimiento y exactitud.

  - ⏱️ **Duración estimada**: 60 min.

### Capítulo 7. Seguridad Avanzada y Auditoría

#### [Práctica 7.1. Configuración Segura de PostgreSQL y SSL/TLS](Capitulo07/Practica7-1/README.md)

  - **Descripción**: Configurar autenticación SCRAM-SHA-256, reglas de acceso y conexiones SSL/TLS; comprobar la identidad del servidor y conservar la continuidad de los reportes comerciales.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 7.2. Implementación de Seguridad a Nivel de Fila (RLS)](Capitulo07/Practica7-2/README.md)

  - **Descripción**: Implementar políticas RLS por región sobre los pedidos y clientes del caso Comercial Andina, verificando lecturas, escrituras y aislamiento de información.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 7.3. Auditoría de Actividades mediante pgaudit](Capitulo07/Practica7-3/README.md)

  - **Descripción**: Instalar y activar pgAudit para generar evidencias de lectura, escritura, DDL y administración de roles, distinguiendo auditoría de sesión y de objetos.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 7.4. Gestión Segura de Roles, Permisos y SECURITY DEFINER](Capitulo07/Practica7-4/README.md)

  - **Descripción**: Administrar roles y privilegios mediante mínimo privilegio y delegación controlada, comparando SECURITY INVOKER y SECURITY DEFINER sobre los datos protegidos.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 7.5. Prevención de Inyección SQL en PL/pgSQL](Capitulo07/Practica7-5/README.md)

  - **Descripción**: Construir rutinas PL/pgSQL con SQL dinámico seguro, validación de identificadores y parametrización de valores, conservando las restricciones RLS.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 7.6. Diseño de Controles de Seguridad y Cumplimiento](Capitulo07/Practica7-6/README.md)

  - **Descripción**: Diseñar y evaluar controles técnicos de seguridad y cumplimiento mediante una matriz de riesgos, evidencias reproducibles, cifrado selectivo y verificación de recuperación.

  - ⏱️ **Duración estimada**: 60 min.

### Capítulo 8. Particionamiento y Extensiones Especiales

#### [Práctica 8.1. Implementación de Particionamiento Declarativo](Capitulo08/Practica8-1/README.md)

  - **Descripción**: Implementar particionamiento declarativo por fecha, reutilizando los pedidos y clientes protegidos de C7; comprobar enrutamiento, integridad, poda y mantenimiento sin alterar el origen.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 8.2. Integración de Datos mediante postgres_fdw](Capitulo08/Practica8-2/README.md)

  - **Descripción**: Integrar un catálogo y metas regionales mediante postgres_fdw, verificar autenticación TLS, permisos remotos y delegación de filtros, sin crear otra base de datos.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 8.3. Diagnóstico de Rendimiento con pg_stat_statements](Capitulo08/Practica8-3/README.md)

  - **Descripción**: Activar pg_stat_statements preservando pgAudit, generar carga analítica controlada y comparar métricas por intervalos para priorizar consultas.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 8.4. Diseño de un Data Warehouse en PostgreSQL](Capitulo08/Practica8-4/README.md)

  - **Descripción**: Diseñar un Data Warehouse dimensional al grano de pedido, cargar dimensiones y hechos desde C8.1 y metas desde FDW, conciliando integridad, exactitud y trazabilidad.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 8.5. Optimización de Consultas Analíticas e Indicadores](Capitulo08/Practica8-5/README.md)

  - **Descripción**: Optimizar reportes históricos y publicar indicadores agregados con medición reproducible, conciliación, control de frescura y permisos de consumo.

  - ⏱️ **Duración estimada**: 60 min.

### Capítulo 9. Monitoreo y Diagnóstico Proactivo

#### [Práctica 9.1. Monitoreo Operativo mediante Vistas de Catálogo](Capitulo09/Practica9-1/README.md)

  - **Descripción**: Consultar vistas del motor, medir actividad por intervalos, identificar esperas y evaluar el mantenimiento y la frescura del DW sin modificar datos comerciales.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 9.2. Diagnóstico de Problemas mediante Logs PostgreSQL](Capitulo09/Practica9-2/README.md)

  - **Descripción**: Localizar los registros reales del clúster, generar eventos controlados, correlacionar errores y latencias y preparar una captura reproducible para pgBadger sin desactivar pgAudit ni modificar datos comerciales.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 9.3. Generación de Reportes con pgBadger](Capitulo09/Practica9-3/README.md)

  - **Descripción**: Instalar pgBadger, procesar la captura real de 9.2, visualizar un reporte HTML y relacionar sus métricas con las estadísticas y la frescura del DW, considerando la cobertura y limitaciones del log.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 9.4. Implementación de Dashboards de Monitoreo](Capitulo09/Practica9-4/README.md)

  - **Descripción**: Desplegar PostgreSQL Exporter, Prometheus y Grafana, validar la cadena de recolección y construir un tablero operativo que combine métricas del motor con la frescura del DW de 8.5, mediante identidades de mínimo privilegio y TLS verificado.

  - ⏱️ **Duración estimada**: 60 min.

### Capítulo 10. Automatización, DevOps y Gestión de Cambios

#### [Práctica 10.1. Versionamiento de Objetos PostgreSQL con Git](Capitulo10/Practica10-1/README.md)

  - **Descripción**: Versionar el contrato de datos de ventas y conectarlo a Power BI Desktop.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 10.2. Automatización de Migraciones con Liquibase](Capitulo10/Practica10-2/README.md)

  - **Descripción**: Aplicar y verificar dos changesets con Liquibase sin repetirlos.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 10.3. Gestión de Migraciones con Flyway](Capitulo10/Practica10-3/README.md)

  - **Descripción**: Aplicar migraciones SQL versionadas con Flyway y consolidar ambos historiales en Power BI.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 10.4. Diseño de una Tubería CI/CD para PostgreSQL](Capitulo10/Practica10-4/README.md)

  - **Descripción**: Automatizar una entrega SQL y comprobar que un fallo detiene la ejecución y revierte la transacción.

  - ⏱️ **Duración estimada**: 60 min.

#### [Práctica 10.5. Simulación de Despliegue Controlado entre DEV, QA y PROD](Capitulo10/Practica10-5/README.md)

  - **Descripción**: Promover la versión de forma controlada y construir dos páginas de informe en Power BI Desktop.

  - ⏱️ **Duración estimada**: 60 min.

---

## 📬 **Contacto y más información**

Si tienes alguna pregunta o necesitas más detalles, no dudes en [contactarnos](mailto:soporte@netec.com). También puedes encontrar más recursos en nuestra [página](https://netec.com).

---

¡Gracias por visitar nuestra plataforma! No olvides revisar todos los laboratorios y comenzar tu viaje de aprendizaje hoy mismo.
