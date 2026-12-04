# Práctica 9.1. Monitoreo Operativo mediante Vistas de Catálogo

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior · Práctica 8.5](../../Capitulo08/Practica8-5/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica9-2/README.md)

## Objetivo

Consultar vistas del motor, medir actividad por intervalos, identificar esperas y evaluar el mantenimiento y la frescura del DW sin modificar datos comerciales.

Duración sugerida: 75–90 minutos.

## Caso empresarial y fundamentos

Comercial Andina publicó sus indicadores en C8. Operaciones necesita distinguir una consulta costosa de una espera por bloqueo o una publicación antigua. Las vistas dinámicas muestran actividad actual; las acumuladas requieren dos muestras y una ventana válida. Los catálogos describen objetos y configuración, no necesariamente rendimiento.

| Concepto | Aplicación |
|---|---|
| `pg_stat_activity` | Una fila por proceso; estado, transacción, consulta y espera. |
| `pg_locks` | Bloqueos concedidos y pendientes; un lock concedido no es por sí mismo un incidente. |
| `pg_blocking_pids()` | Identifica bloqueadores de una sesión, incluyendo esperas en cola. |
| `pg_stat_database` | Contadores por base: transacciones, bloques, temporales y deadlocks. |
| `pg_stat_io` | I/O agregado por backend, objeto y contexto; no por tabla o consulta. |
| `pg_stat_wal` / `pg_stat_checkpointer` | Actividad WAL y checkpoints de la instancia. |
| `pg_stat_statements` | Consultas normalizadas y estadísticas acumuladas; no es un registro individual. |
| `stats_reset` | Marca de reinicio de estadísticas; comparar solo ventanas compatibles. |

```mermaid
flowchart LR
 A[8.5 DW publicado] --> B[Sesiones y bloqueos]
 B --> C[Dos muestras]
 C --> D[IO y mantenimiento]
 D --> E[Diagnóstico y evidencias]
 E --> F[9.2 Logs]
```

## Preparación común

**PowerShell:**

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

**Bash:**

```bash
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

**SQL:**

```sql
SELECT current_database(),current_setting('server_version'),pg_is_in_recovery();
SELECT * FROM lab_c8_dw.v_frescura;
SELECT count(*) AS hechos FROM lab_c8_dw.fact_pedido;
SELECT sum(pedidos) AS confirmados FROM lab_c8_dw.mv_kpi_mensual;
SHOW shared_preload_libraries;
SHOW ssl;
```

Esperar 18.x, `false` y objetos de 8.5 existentes. Los conteos originales de referencia son 200.000 hechos y 180.000 confirmados, pero no se fuerzan. Si falta la vista de frescura, volver a [8.5](../../Capitulo08/Practica8-5/README.md). Usar sesión administrativa local, no una identidad regional. No copiar texto SQL sensible a evidencias. En DBeaver usar conexiones físicas independientes para el bloqueo; los metacomandos psql no son SQL.

## Tarea 1. Inspeccionar actividad y configuración

```sql
-- Contexto de la instancia y límites, sin modificar configuración.
SELECT pg_postmaster_start_time(),pg_conf_load_time();
SELECT name,setting,unit,source,pending_restart FROM pg_settings
WHERE name IN ('max_connections','track_activities','track_counts',
 'track_io_timing','track_wal_io_timing','shared_preload_libraries');
-- Sesiones de cliente de nuestra base; no se devuelve texto de consultas.
SELECT pid,usename,application_name,state,wait_event_type,wait_event,
 clock_timestamp()-xact_start AS edad_transaccion,
 CASE WHEN state='active' THEN clock_timestamp()-query_start END AS duracion_activa
FROM pg_stat_activity WHERE datname=current_database() AND backend_type='client backend'
ORDER BY xact_start NULLS LAST;
-- Uso de conexiones de cliente de toda la instancia (no solo lab_storage).
SELECT count(*) FILTER(WHERE backend_type='client backend') AS conexiones,
 current_setting('max_connections')::int AS maximo
FROM pg_stat_activity;
```

`idle` no significa fallo; `idle in transaction` puede retener locks y snapshots. `state='active'` con wait_event no nulo significa que el backend espera algo durante la ejecución. `max_connections` incluye reservas; la proporción anterior no representa capacidad libre exacta. Revisar permisos si la vista oculta campos.

## Tarea 2. Reproducir un bloqueo seguro

```sql
-- Objetos exclusivos del capítulo; primera ejecución.
CREATE SCHEMA IF NOT EXISTS lab_c9_monitoreo;
REVOKE ALL ON SCHEMA lab_c9_monitoreo FROM PUBLIC;
CREATE TABLE IF NOT EXISTS lab_c9_monitoreo.prueba_lock(id int PRIMARY KEY,valor int NOT NULL);
INSERT INTO lab_c9_monitoreo.prueba_lock VALUES (1,0) ON CONFLICT(id) DO NOTHING;
SELECT * FROM lab_c9_monitoreo.prueba_lock;
```

Abrir tres terminales PowerShell; en cada una ejecutar `docker exec -it -u postgres postgres-ca-debian13-lab psql -X -p 5432 -d lab_storage`. No ejecutar los tres bloques en una misma conexión.

**Sesión A (bloqueador):**

```sql
SET application_name='c9_lock_A';
BEGIN;
SET LOCAL idle_in_transaction_session_timeout='3min';
UPDATE lab_c9_monitoreo.prueba_lock SET valor=valor+1 WHERE id=1;
-- Dejar abierta la transacción solo durante la observación.
```

**Sesión B (bloqueada):**

```sql
SET application_name='c9_lock_B';
BEGIN;
SET LOCAL lock_timeout='60s';
UPDATE lab_c9_monitoreo.prueba_lock SET valor=valor+2 WHERE id=1;
-- Espera hasta liberar A o vencer lock_timeout.
```

**Sesión C (observador, ejecutar mientras B espera):**

```sql
SELECT a.pid AS bloqueado,a.application_name,a.wait_event_type,a.wait_event,
 b.pid AS bloqueador,b.application_name AS app_bloqueador,b.state,
 clock_timestamp()-b.xact_start AS edad_bloqueador
FROM pg_stat_activity a
CROSS JOIN LATERAL unnest(pg_blocking_pids(a.pid)) AS p(pid)
JOIN pg_stat_activity b ON b.pid=p.pid
WHERE a.datname='lab_storage' AND a.application_name='c9_lock_B';
SELECT pid,locktype,mode,granted,relation::regclass
FROM pg_locks WHERE pid IN (SELECT pid FROM pg_stat_activity
 WHERE application_name IN ('c9_lock_A','c9_lock_B')) ORDER BY pid,granted;
```

Esperar B bloqueada por A, habitualmente espera de tipo Lock. No todos los locks tendrán relación visible; una espera de fila puede aparecer como bloqueo de transactionid. Ejecutar `ROLLBACK;` primero en A y luego en B cuando termine el UPDATE; si B agotó el timeout, ejecutar igualmente `ROLLBACK;`. C comprueba:

```sql
SELECT * FROM lab_c9_monitoreo.prueba_lock;
SELECT pid,application_name,pg_blocking_pids(pid) FROM pg_stat_activity
WHERE application_name IN ('c9_lock_A','c9_lock_B');
```

Esperar valor inicial intacto y ausencia de bloqueadores. No utilizar `pg_terminate_backend` sobre sesiones ajenas.

## Tarea 3. Capturar muestras y calcular tasas

```sql
-- Persistir únicamente contadores agregados, sin consultas ni nombres de usuarios.
CREATE TABLE IF NOT EXISTS lab_c9_monitoreo.muestras_bd(
 id_muestra bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 capturado timestamptz NOT NULL, arranque timestamptz NOT NULL,
 stats_reset timestamptz, commits bigint NOT NULL, rollbacks bigint NOT NULL,
 hits bigint NOT NULL, reads bigint NOT NULL, temp_bytes bigint NOT NULL, deadlocks bigint NOT NULL
);
CREATE OR REPLACE FUNCTION lab_c9_monitoreo.capturar_bd() RETURNS bigint
LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog,pg_temp AS $$
 INSERT INTO lab_c9_monitoreo.muestras_bd(capturado,arranque,stats_reset,commits,rollbacks,hits,reads,temp_bytes,deadlocks)
 SELECT clock_timestamp(),pg_postmaster_start_time(),stats_reset,xact_commit,xact_rollback,
 blks_hit,blks_read,temp_bytes,deadlocks FROM pg_stat_database WHERE datname=current_database()
 RETURNING id_muestra;
$$;
REVOKE EXECUTE ON FUNCTION lab_c9_monitoreo.capturar_bd() FROM PUBLIC;
-- Captura inicial en autocommit.
SELECT lab_c9_monitoreo.capturar_bd();
```

En otra sesión ejecutar varias veces la consulta de 8.5 (sin cambiar datos):

```sql
SELECT c.region,date_trunc('month',f.fecha)::date AS mes,count(*) AS pedidos,sum(f.total) AS importe
FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
WHERE f.estado='CONFIRMADO' GROUP BY 1,2 ORDER BY 2,1;
SELECT * FROM lab_c8_dw.mv_kpi_mensual ORDER BY region,mes;
```

Esperar al menos 15 segundos desde la primera muestra y a que la sesión de carga quede inactiva. En la sesión observadora, autocommit:

```sql
SELECT pg_stat_clear_snapshot(); -- Descarta snapshot local, NO reinicia contadores.
SELECT lab_c9_monitoreo.capturar_bd();
WITH ultimas AS (SELECT * FROM lab_c9_monitoreo.muestras_bd ORDER BY id_muestra DESC LIMIT 2),
 d AS (SELECT *,lag(capturado) OVER w AS anterior,lag(arranque) OVER w AS arranque_anterior,
 lag(stats_reset) OVER w AS reset_anterior,commits-lag(commits) OVER w AS dc,
 rollbacks-lag(rollbacks) OVER w AS dr,hits-lag(hits) OVER w AS dh,
 reads-lag(reads) OVER w AS dl,temp_bytes-lag(temp_bytes) OVER w AS dt,
 deadlocks-lag(deadlocks) OVER w AS dd FROM ultimas WINDOW w AS(ORDER BY id_muestra)),
 v AS (SELECT *,extract(epoch FROM capturado-anterior) AS segundos,
 arranque=arranque_anterior AND stats_reset IS NOT DISTINCT FROM reset_anterior
 AND least(dc,dr,dh,dl,dt,dd)>=0 AND anterior IS NOT NULL AS compatible FROM d)
SELECT capturado,segundos,compatible,
 CASE WHEN compatible AND segundos>0 THEN round((dc+dr)/segundos,2) END AS tps,
 CASE WHEN compatible THEN round(100.0*dh/NULLIF(dh+dl,0),2) END AS cache_pct,
 CASE WHEN compatible THEN dt END AS bytes_temporales,
 CASE WHEN compatible THEN dd END AS deadlocks_nuevos
FROM v WHERE anterior IS NOT NULL;
```

Los contadores pueden actualizarse con retraso. TPS incluye todas las transacciones de la base, incluso el observador; no es QPS. Un ratio NULL significa denominador cero o ventana inválida, no 0%. No ejecutar `pg_stat_reset()` ni `pg_stat_statements_reset()`.

## Tarea 4. Analizar I/O, WAL, checkpoints y mantenimiento

```sql
-- PG18: I/O agregado por tipo de backend, objeto y contexto.
SELECT backend_type,object,context,reads,read_bytes,writes,write_bytes,
 read_time,write_time,stats_reset FROM pg_stat_io ORDER BY backend_type,object,context;
SELECT wal_records,wal_fpi,wal_bytes,wal_buffers_full,stats_reset FROM pg_stat_wal;
SELECT * FROM pg_stat_checkpointer;
-- Tablas y materializaciones C8: estimaciones y mantenimiento.
SELECT schemaname,relname,n_live_tup,n_dead_tup,last_autovacuum,last_autoanalyze,
 seq_scan,idx_scan FROM pg_stat_user_tables WHERE schemaname IN ('lab_c8_dw','lab_c8_integrador')
ORDER BY n_dead_tup DESC;
SELECT datname,age(datfrozenxid) AS edad_xid FROM pg_database WHERE datallowconn ORDER BY 2 DESC;
SELECT pid,relid::regclass,phase FROM pg_stat_progress_vacuum;
SELECT pid,relid::regclass,phase FROM pg_stat_progress_create_index;
SELECT application_name,state,sync_state FROM pg_stat_replication;
```

Las vistas de progreso y replicación pueden estar vacías, resultado normal sin operación activa o réplica conectada. Tiempos I/O dependen de `track_io_timing`; cero no demuestra ausencia de latencia. `n_dead_tup` es estimación. No ejecutar VACUUM FULL ni crear índices por un único indicador.

**Bash (otra terminal, opcional):**

```bash
# Diagnóstico complementario si sysstat ya está instalado.
command -v iostat && iostat -xz 1 3
command -v vmstat && vmstat 1 3
df -h /var/lib/postgresql
```

Los contenedores pueden ver estadísticas del host o dispositivos compartidos; no atribuir toda CPU/I/O a PostgreSQL. Para métricas de contenedor desde el anfitrión usar `docker stats --no-stream postgres-ca-debian13-lab`.

## Tarea 5. Diagnosticar consultas y frescura del DW

```sql
-- Reutilizar pg_stat_statements de 8.3; confirmar esquema public o adaptar.
SELECT extnamespace::regnamespace FROM pg_extension WHERE extname='pg_stat_statements';
SELECT dealloc,stats_reset FROM public.pg_stat_statements_info;
SELECT queryid,calls,round(total_exec_time::numeric,2) AS total_ms,
 round(mean_exec_time::numeric,2) AS media_ms,shared_blks_read,temp_blks_written,stats_since
FROM public.pg_stat_statements WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND query LIKE '%lab_c8_dw.%' ORDER BY total_exec_time DESC LIMIT 10;
-- Comparar planes sin alterar los datos ni refrescar vistas.
EXPLAIN (ANALYZE,BUFFERS) SELECT * FROM lab_c8_dw.v_kpi_mensual ORDER BY region,mes;
EXPLAIN (ANALYZE,BUFFERS) SELECT * FROM lab_c8_dw.mv_kpi_mensual ORDER BY region,mes;
```

No interpretar media acumulada como p95 ni atribuir toda latencia a I/O. Si hay desalojos, resets o cambios en stats_since, comparar con precaución. Si PGSS no está activo, volver a 8.3; no eliminar pgAudit al precargar.

```sql
-- Vistas operativas privadas. La vista de frescura no expone hechos ni clientes.
CREATE OR REPLACE VIEW lab_c9_monitoreo.v_sesiones AS
SELECT clock_timestamp() AS capturado,state,count(*) AS sesiones
FROM pg_stat_activity WHERE datname='lab_storage' AND backend_type='client backend' GROUP BY state;
CREATE OR REPLACE VIEW lab_c9_monitoreo.v_frescura AS
SELECT publicado_en,ultimo_lote_publicado FROM lab_c8_dw.v_frescura;
SELECT * FROM lab_c9_monitoreo.v_sesiones;
SELECT publicado_en,ultimo_lote_publicado,
 round(extract(epoch FROM clock_timestamp()-publicado_en)/60,2) AS minutos_desde_publicacion
FROM lab_c9_monitoreo.v_frescura;
```

Una publicación antigua no necesariamente implica un lote pendiente: verificar `ultimo_lote_publicado`, calendario ETL y SLO. La edad de publicación es distinta de la fecha máxima del hecho. No refrescar para ocultar una alerta. Conservar estas vistas para 9.4.

## Resultado esperado y evidencias

- Actividad y configuración identificadas; sesión bloqueada y bloqueador correlacionados.
- Transacciones de prueba revertidas y datos C8 intactos.
- Dos muestras con TPS, ratio de caché y deltas válidos o NULL justificado.
- Interpretación de I/O, WAL, mantenimiento y PGSS sin reset global.
- Vista de frescura y diagnóstico del DW con tiempos reales.

**Reto:** comparar tres ventanas de 30 segundos (reposo, consultas DW, lectura de materialización) y explicar por qué TPS y latencia pueden cambiar independientemente. No forzar una mejora porcentual.

**Diagnóstico:** `permission denied` exige revisar rol, no conceder superusuario; vista de progreso vacía puede ser normal; bloqueo no visible implica que B ya terminó o no se usaron conexiones independientes; estadísticas sin cambios requieren esperar flush y autocommit. Si una transacción quedó abierta, revertirla en su propia sesión.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Monitoring database activity*. https://www.postgresql.org/docs/18/monitoring-stats.html

PostgreSQL Global Development Group. (s. f.-b). *Viewing locks*. https://www.postgresql.org/docs/18/monitoring-locks.html

PostgreSQL Global Development Group. (s. f.-c). *Explicit locking*. https://www.postgresql.org/docs/18/explicit-locking.html

PostgreSQL Global Development Group. (s. f.-d). *pg_stat_statements*. https://www.postgresql.org/docs/18/pgstatstatements.html

[⬅️ Anterior · Práctica 8.5](../../Capitulo08/Practica8-5/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica9-2/README.md)
