# Capítulo 9 · Monitoreo y Diagnóstico Proactivo

**Netec · PostgreSQL Avanzado · El Salvador · PostgreSQL 18 · Debian 13**

[⬅️ Capítulo 8](../Capitulo08/README.md) · [Práctica 8.5](../Capitulo08/Practica8-5/README.md) · [Repositorio general](../README.md) · [Comenzar práctica 9.1](Practica9-1/README.md)

## Continuidad

Comercial Andina ya dispone de datos particionados, integración FDW, estadísticas de consultas y un Data Warehouse. En la práctica 8.5 se construyeron `lab_c8_dw.v_kpi_mensual`, `v_kpi_tendencia`, `mv_kpi_mensual`, `mv_kpi_tendencia`, `publicaciones` y `v_frescura`. Esta última vista expone `id_carga`, `publicado_en`, `fecha_maxima_fuente`, `fin_carga` y `ultimo_lote_publicado`. C9 convierte esas publicaciones en un servicio observable: medimos su rendimiento, diagnosticamos incidentes y vigilamos su frescura sin modificar los hechos ni los indicadores comerciales.

Se reutilizan los 10.000 clientes, 200.000 pedidos y 180.000 confirmados de la carga de referencia, si no ha cambiado. Los conteos reales prevalecen. No se generan clientes ni pedidos nuevos. Se mantiene `lab_storage`, el contenedor `postgres-ca-debian13-lab`, clúster 18/main, puerto interno 5432 y puerto anfitrión 55432 si continúa publicado. Se conservan TLS, RLS, pgAudit y pg_stat_statements. Las únicas escrituras SQL de C9 son objetos de monitorización y una tabla de prueba independiente, además de identidades y permisos específicos.

**Navegación bidireccional:** extraer `Capitulo09` al mismo nivel que `Capitulo08`. La práctica 9.1 enlaza a `../../Capitulo08/Practica8-5/README.md`. El README 8.5 actualizado se entrega por separado; si hay cambios posteriores en Git, incorporar únicamente el enlace siguiente, sin reemplazar el trabajo del equipo:

```markdown
[Capítulo 9 · Práctica 9.1 ➡️](../../Capitulo09/Practica9-1/README.md)
```

## Objetivo general

Implementar una estrategia reproducible de observabilidad para PostgreSQL 18 que combine vistas del motor, registros de eventos, análisis con pgBadger y tableros de series temporales mediante Prometheus y Grafana, aplicando mínimo privilegio, protección de evidencias y criterios de diagnóstico.

## Laboratorios

| Práctica | Tema | Duración sugerida | Acceso |
|---|---|---:|---|
| 9.1 | Monitoreo Operativo mediante Vistas de Catálogo | 75–90 min | [README](Practica9-1/README.md) |
| 9.2 | Diagnóstico de Problemas mediante Logs PostgreSQL | 60–75 min | [README](Practica9-2/README.md) |
| 9.3 | Generación de Reportes con pgBadger | 60–75 min | [README](Practica9-3/README.md) |
| 9.4 | Implementación de Dashboards de Monitoreo | 120–150 min | [README](Practica9-4/README.md) |

Total estimado: 315–390 minutos (5 h 15 min–6 h 30 min), sin descansos, descarga de imágenes ni resolución de incidencias. Para sesiones de una hora, el instructor puede preparar previamente imágenes y certificados de 9.4. La última práctica integra los subtemas 9.4 y 9.5; no se crea una práctica 9.5 adicional.

## Mapa de aprendizaje

```mermaid
flowchart LR
 A[8.5 DW y KPI] --> B[9.1 Actividad y contadores]
 B --> C[9.2 Logs y SQLSTATE]
 C --> D[9.3 Reporte HTML]
 B --> E[9.4 Exporter y Prometheus]
 D --> E
 A --> F[Frescura DW]
 E --> G[Grafana y alertas]
 F --> G
```

## Preparación común

**PowerShell (anfitrión Windows con Docker Desktop en modo contenedores Linux):**

```powershell
# Confirmar que el contenedor existente está en ejecución.
docker ps --filter name=postgres-ca-debian13-lab
docker exec -it -u root postgres-ca-debian13-lab bash
```

**Bash (dentro del contenedor):**

```bash
# Identificar el clúster principal; no utilizar las réplicas de C4.
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

**SQL (psql o DBeaver):**

```sql
SELECT current_database(),current_setting('server_version'),pg_is_in_recovery();
SELECT to_regclass('lab_c8_dw.fact_pedido'),to_regclass('lab_c8_dw.mv_kpi_mensual'),
       to_regclass('lab_c8_dw.v_frescura');
SELECT * FROM lab_c8_dw.v_frescura;
SHOW ssl;
SHOW shared_preload_libraries;
SELECT extname,extversion,extnamespace::regnamespace FROM pg_extension
WHERE extname IN ('pgaudit','pg_stat_statements');
```

Esperar base `lab_storage`, 18.x, `false`, objetos C8 existentes, TLS activo y bibliotecas de C7/C8 conservadas. Si faltan, completar el laboratorio previo; no inventar objetos ni reiniciar estadísticas. Los ejemplos SQL administrativos se ejecutan por socket local. DBeaver usa la conexión TLS existente. No pegar Bash ni metacomandos psql en DBeaver. Trabajar en autocommit salvo transacciones explícitas. Las tareas de creación son de primera ejecución; si existen objetos C9, inspeccionarlos antes de continuar. No ejecutar en producción.

## Herramientas y recursos

| Componente | Dónde | Función | Puerto |
|---|---|---|---|
| PostgreSQL 18 | Contenedor original | Vistas, estadísticas, DW y logs | 5432 interno |
| pgBadger | Debian 13 original | Reporte HTML de logs | Ninguno |
| curl / sysstat | Debian 13 original | Pruebas HTTP y diagnóstico complementario | Ninguno |
| postgres_exporter | Contenedor `c9-exporter` | Endpoint de métricas | 9187 interno |
| Prometheus | Contenedor `c9-prometheus` | Captura, almacenamiento y reglas | 9090 local |
| Grafana | Contenedor `c9-grafana` | Dashboards y fuente SQL | 3000 local |

No se construye una imagen Docker personalizada: se descargan imágenes publicadas y se verifican sus versiones. La red adicional `c9-monitor` se crea con Docker CLI y se conecta al contenedor PostgreSQL existente. No modifica los archivos de infraestructura originales. Se requiere autorización para instalar paquetes, agregar la red, ajustar el HBA de dos roles y, si se usa el certificado C7 original (SAN localhost/127.0.0.1), añadir el nombre DNS `c9-postgres` al certificado con la misma CA. No se desactiva TLS. Se necesitan recursos disponibles para tres contenedores adicionales, acceso al registro de imágenes y puertos locales 9090/3000 libres. Como referencia de laboratorio, reservar 2–4 GB adicionales de RAM y espacio para imágenes y series temporales; medir consumo real.

```mermaid
flowchart LR
 subgraph PG[Contenedor original]
  P[PostgreSQL 18 lab_storage] --> L[Logs]
  L --> B[pgBadger HTML]
 end
 subgraph NET[Red Docker c9-monitor]
  E[postgres_exporter 9187]
  M[Prometheus 9090]
  G[Grafana 3000]
 end
 P -->|TLS y rol c9_exporter| E
 E -->|scrape HTTP interno| M
 M -->|PromQL| G
 P -->|TLS y rol c9_dashboard| G
 M --> R[Reglas de alerta]
```

Prometheus consulta al exporter; la flecha representa flujo de datos. Los puertos web se publican únicamente en 127.0.0.1 del anfitrión. El HTTP interno y local se acepta para el entorno didáctico aislado; en producción se requiere TLS/autenticación y control de red también en estas interfaces. No se despliega Alertmanager: se comprueba el estado de reglas en Prometheus, no el envío de notificaciones. CPU y memoria requieren métricas de host/contenedor adicionales (Node Exporter/cAdvisor); no se inventan a partir de PostgreSQL.

## Fundamentos y glosario

| Subtema | Conceptos y criterios |
|---|---|
| 9.1 Vistas de Catálogo para Monitoreo Operativo | Catálogos, actividad instantánea, contadores acumulados, wait events, bloqueo, I/O, WAL, checkpoint, deltas. |
| 9.2 Análisis e Interpretación de Logs PostgreSQL | SQLSTATE, severidad, PID, aplicación, prefijo, destino, rotación, retención y correlación. |
| 9.3 Generación de Reportes de Salud mediante pgBadger | Parser, ventana de captura, HTML, consultas lentas, frecuencia, cobertura y sesgo del registro. |
| 9.4 Integración con Plataformas de Monitoreo Empresarial | Exporter, scrape, series temporales, etiquetas, PromQL, fuente de datos, mínimo privilegio. |
| 9.5 Diseño de Dashboards e Indicadores Operativos | Gauge, counter, TPS, ratio de caché, SLI/SLO, frescura, umbral, persistencia y No Data. |

Un contador crece hasta reinicio o reset; una gauge puede subir y bajar. `up` mide el éxito de scrape, no la disponibilidad de PostgreSQL; `pg_up` (si la versión lo expone) mide la conexión del exporter a la base. Una media de latencia no equivale a p95. El ratio de bloques encontrados en buffers compartidos no mide directamente la caché del SO ni el disco físico. Los logs solo muestran eventos registrados; un reporte vacío no prueba ausencia de incidentes.

## Dependencias y objetos acumulativos

| Práctica | Reutiliza | Conserva para la siguiente |
|---|---|---|
| 9.1 | DW, materializaciones, PGSS de C8 | `lab_c9_monitoreo.prueba_lock`, `muestras_bd`, `v_sesiones`, `v_frescura` |
| 9.2 | Tabla de prueba, consultas DW, configuración C7 | Captura stderr de una ventana y metadatos en `/root/c9-evidencias` |
| 9.3 | Captura 9.2 | Reporte HTML privado, versión y conclusiones |
| 9.4 | Vistas C9, frescura C8 y evidencias anteriores | Roles `c9_exporter`, `c9_dashboard`, `c9_metricas_owner`, función `bloqueados()`, red, contenedores, volúmenes y dashboard |

Las evidencias y archivos de ejecución se crean localmente siguiendo los bloques del README; el ZIP contiene exclusivamente cinco README. No incluir logs, contraseñas, claves, env files, reportes HTML con SQL ni exportaciones de configuración sensibles en Git. El rol pg_monitor puede observar información sensible del motor; se reserva para el exporter, no para usuarios comerciales. No se reinician estadísticas globales, no se termina ninguna sesión ajena y no se ejecuta carga de escritura sobre el DW.

## Consolidación y ejercicio integrador

**Escenario:** la gerencia informa que el tablero comercial tarda más y que la publicación podría estar desactualizada. El equipo debe diferenciar latencia, bloqueo, falta de datos, fallo de scrape y lote no publicado.

1. Capturar una línea base de sesiones, bloqueos, TPS, I/O y mantenimiento. Registrar hora y reinicios.
2. Ejecutar la consulta de agregación del DW y reproducir una espera únicamente en `prueba_lock`; liberar ambas transacciones.
3. Correlacionar los eventos del log por PID, hora, SQLSTATE y aplicación; generar el reporte pgBadger de esa ventana.
4. Comprobar el exporter, el target Prometheus, las consultas PromQL y la conexión SQL de Grafana con TLS.
5. Construir paneles de scrape, conexión, transacciones, sesiones, bloqueos y frescura. Simular caída del exporter, no del servidor de datos.
6. Recuperar el exporter, verificar alerta resuelta, comprobar que los datos C8 y controles C7 siguen intactos y documentar un runbook.

### Evaluación (100 puntos)

| Criterio | Puntos |
|---|---:|
| Vistas, deltas válidos y bloqueo controlado | 25 |
| Captura de logs, correlación y privacidad | 20 |
| Reporte pgBadger y análisis crítico | 20 |
| Infraestructura, TLS y mínimo privilegio | 15 |
| Dashboard, alertas, recuperación y continuidad | 20 |

### Evidencias y cierre

Registrar fecha/hora, versión, comando, resultado real, interpretación, responsable y acción. Las capturas de pantalla deben mostrar Targets UP, consulta PromQL con datos, datasource de Grafana conectado, paneles y alerta de prueba; no mostrar secretos. Conservar datos C8 y objetos C9. Los pasos de detención/reinicio y retirada de infraestructura están en 9.4. No eliminar volúmenes ni configuraciones previas automáticamente.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Monitoring database activity*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/monitoring-stats.html

PostgreSQL Global Development Group. (s. f.-b). *Error reporting and logging*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/runtime-config-logging.html

PostgreSQL Global Development Group. (s. f.-c). *pg_stat_statements*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/pgstatstatements.html

Darold, G. (s. f.). *pgBadger: PostgreSQL log analyzer*. https://pgbadger.darold.net/

Prometheus Community. (s. f.). *PostgreSQL exporter*. GitHub. https://github.com/prometheus-community/postgres_exporter

Prometheus Authors. (s. f.). *Prometheus documentation*. https://prometheus.io/docs/introduction/overview/

Grafana Labs. (s. f.). *Grafana documentation*. https://grafana.com/docs/grafana/latest/

Docker, Inc. (s. f.). *Bridge network driver*. https://docs.docker.com/engine/network/drivers/bridge/

[⬅️ Capítulo 8](../Capitulo08/README.md) · [Práctica 8.5](../Capitulo08/Practica8-5/README.md) · [Comenzar práctica 9.1 ➡️](Practica9-1/README.md)
