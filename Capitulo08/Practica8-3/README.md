# Práctica 8.3. Diagnóstico de Rendimiento con pg_stat_statements

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica8-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica8-4/README.md)

## Objetivo

Activar pg_stat_statements preservando pgAudit, generar carga analítica controlada y comparar métricas por intervalos para priorizar consultas.

Duración sugerida: 60–75 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Configuración C7] --> B[Precarga PGSS]
 B --> C[Captura inicial]
 C --> D[Carga C8]
 D --> E[Deltas y EXPLAIN]
 E --> F[Hipótesis de mejora]
```

## Preparación común

**PowerShell (anfitrión):**

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

**Bash (contenedor Debian 13):**

```bash
# Identificar el clúster principal; no utilizar réplicas ni clústeres HA.
pg_lsclusters
# Sesión administrativa autorizada, por socket local.
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

**SQL (psql o DBeaver):**

```sql
SELECT current_database() AS base,
       current_setting('server_version') AS version,
       pg_is_in_recovery() AS replica;
SELECT current_user, session_user;
```

Esperar `lab_storage`, 18.x y `false`. DBeaver usa la conexión existente (puerto anfitrión 55432 si sigue publicado) y la confianza TLS configurada en C7. Las órdenes de psql (`\q`, `\gexec`, `\password`) y Bash no son SQL de DBeaver. Trabajar en autocommit salvo transacciones explícitas. Los bloques de creación son para primera ejecución; si existen objetos C8, inspeccionarlos antes de repetir. Ante un error en una transacción, ejecutar `ROLLBACK;` y diagnosticar. No modificar Docker Compose, Dockerfile ni entrypoint. No ejecutar en producción.

La extracción global se realiza exclusivamente con la sesión administrativa autorizada del laboratorio: `postgres` puede omitir RLS por ser superusuario. Esto no habilita a vendedores ni concede BYPASSRLS a nuevos roles. Las copias analíticas son activos nuevos: quedan privadas hasta publicar un agregado aprobado. No exportar nombres, credenciales ni datos sensibles a Git.

## Caso empresarial y fundamentos

Comercial Andina necesita distinguir reportes lentos de reportes frecuentes. `pg_stat_statements` acumula métricas por usuario, base, queryid y nivel de sentencia; no es un historial individual ni reemplaza pgAudit. El tiempo total permite priorizar consumo acumulado, mientras el promedio identifica latencia por ejecución. Las métricas pueden reiniciarse o perder entradas por capacidad; comparar ventanas válidas, no solo acumulados.

| Métrica | Interpretación |
|---|---|
| calls | Número de ejecuciones contabilizadas. |
| total_exec_time / mean_exec_time | Milisegundos acumulados / promedio de ejecución; no incluyen planificación. |
| rows | Filas recuperadas o afectadas acumuladas. |
| shared_blks_hit / read | Bloques encontrados en buffers compartidos / leídos hacia buffers; read no prueba lectura física de disco. |
| temp_blks_written | Escrituras de bloques temporales; investigar derrames y operadores. |
| queryid | Identificador de consulta normalizada, no estable globalmente entre versiones o bases. |
| stats_since | Inicio de la recopilación de esa entrada. |
| dealloc / stats_reset | Desalojos de entradas y último reinicio global en `pg_stat_statements_info`. |

## Tarea 1. Verificar disponibilidad y preservar la configuración

```sql
SELECT name,default_version,installed_version FROM pg_available_extensions
WHERE name IN ('pg_stat_statements','pgaudit','postgres_fdw','pgcrypto','pg_trgm','btree_gist');
SELECT extname,extversion FROM pg_extension ORDER BY 1;
SHOW shared_preload_libraries;
SHOW compute_query_id;
SHOW pgaudit.log;
SELECT name,setting,source,pending_restart FROM pg_settings
WHERE name IN ('shared_preload_libraries','compute_query_id','pgaudit.log');
```

`pg_stat_statements` se distribuye como módulo adicional; si no está disponible, comprobar los paquetes instalados compatibles con PG18, sin instalar paquetes de otra versión. PostGIS es externo; no se instala en esta práctica. Si `pgaudit` no está precargado, detenerse y resolver 7.3. Si `compute_query_id=off`, revisar la política y cambiar a `auto` solo con autorización; no desactivar el cálculo de queryid. Si PGSS ya está precargado y activo, saltar el reinicio.

## Tarea 2. Precargar sin eliminar pgAudit

Salir de psql y crear respaldo de la configuración antes del cambio:

```bash
BACKUP=$(mktemp -d /root/c8-pgss-XXXXXX)
chmod 700 "$BACKUP"
DATA=$(runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -c 'SHOW data_directory;')
CONF=$(runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -c 'SHOW config_file;')
cp -p "$CONF" "$BACKUP/postgresql.conf"
if [ -f "$DATA/postgresql.auto.conf" ]; then
  cp -p "$DATA/postgresql.auto.conf" "$BACKUP/"
fi
printf 'Respaldo: %s\n' "$BACKUP"
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

En psql, fuera de una transacción, inspeccionar la lista y generar la sentencia sin eliminar las bibliotecas existentes. Si hay rutas o nombres entrecomillados no convencionales, revisar manualmente antes de aplicar.

```sql
SHOW shared_preload_libraries;
SELECT format('ALTER SYSTEM SET shared_preload_libraries = %L',
 concat_ws(', ',NULLIF(current_setting('shared_preload_libraries'),''),'pg_stat_statements'))
WHERE NOT ('pg_stat_statements'=ANY(regexp_split_to_array(
 replace(current_setting('shared_preload_libraries'),'"',''),'\s*,\s*')))
\gexec
SELECT sourcefile,sourceline,name,setting,error FROM pg_file_settings
WHERE name='shared_preload_libraries' OR error IS NOT NULL;
```

En DBeaver, ejecutar el SELECT con punto y coma y ejecutar por separado el ALTER SYSTEM generado, en autocommit. Si no hay fila, ya está presente. Si hay errores en archivos, no reiniciar. El cambio requiere reinicio, no solo reload. Coordinar con el instructor; salir de psql:

```bash
pg_ctlcluster 18 main restart
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

```sql
SHOW shared_preload_libraries;
SHOW ssl;
SHOW pgaudit.log;
SHOW compute_query_id;
CREATE EXTENSION IF NOT EXISTS pg_stat_statements WITH SCHEMA public;
SELECT e.extname,e.extversion,n.nspname FROM pg_extension e
JOIN pg_namespace n ON n.oid=e.extnamespace
WHERE e.extname IN ('pgaudit','pg_stat_statements');
SHOW pg_stat_statements.track;
SHOW pg_stat_statements.track_planning;
SELECT * FROM public.pg_stat_statements_info;
```

Se espera que ambas bibliotecas sigan activas, TLS esté habilitado y la auditoría de C7 permanezca. Si la extensión ya existe en otro esquema, adaptar `public.` a su esquema real. `track=top` basta para este laboratorio; `track_planning` tiene coste y no se activa globalmente. Si falla el arranque, consultar el log del clúster y restaurar el valor previo con el instructor, sin revertir otros cambios posteriores.

## Tarea 3. Generar carga representativa y priorizar consultas

Ejecutar las siguientes consultas varias veces en la misma sesión. No usar pgbench sobre datos protegidos ni generar escrituras artificiales. Si el parámetro `track` es `none`, el administrador puede activar `SET pg_stat_statements.track='top';` solo en su sesión.

```sql
-- Q1: reporte por región, consumo acumulado.
SELECT region,count(*) AS pedidos,sum(total) AS importe
FROM lab_c8_integrador.pedidos_hist WHERE estado='CONFIRMADO' GROUP BY region;
-- Q2: reporte histórico mensual.
SELECT date_trunc('month',fecha)::date AS mes,count(*),sum(total)
FROM lab_c8_integrador.pedidos_hist WHERE estado='CONFIRMADO' GROUP BY 1 ORDER BY 1;
-- Q3: búsqueda selectiva por cliente; adaptar al id observado.
SELECT id_cliente,count(*),sum(total) FROM lab_c8_integrador.pedidos_hist
WHERE id_cliente=1 GROUP BY 1;
-- Top de consumo de la base actual; no exponer textos de otros usuarios.
SELECT queryid,calls,round(total_exec_time::numeric,2) AS total_ms,
 round(mean_exec_time::numeric,2) AS media_ms,rows,shared_blks_hit,shared_blks_read,
 temp_blks_written,left(query,140) AS consulta
FROM public.pg_stat_statements
WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND userid=(SELECT oid FROM pg_roles WHERE rolname=current_user)
 AND toplevel AND query LIKE '%lab_c8_integrador.pedidos_hist%'
ORDER BY total_exec_time DESC LIMIT 10;
```

Cambiar el ORDER BY a `calls DESC` y `mean_exec_time DESC`; explicar por qué las tres prioridades pueden diferir. El filtro textual es didáctico, no una clasificación completa de carga. No conceder `pg_read_all_stats` a usuarios comerciales.

## Tarea 4. Comparar dos capturas sin reset global

Mantener la misma conexión. Las tablas temporales desaparecen al cerrar la sesión. Ejecutar una vez; si se repite, usar una sesión nueva. No ejecutar `pg_stat_statements_reset()`.

```sql
-- Captura inicial después de haber ejecutado Q1–Q3 al menos una vez.
CREATE TEMP TABLE c8_pgss_info_a AS SELECT * FROM public.pg_stat_statements_info;
CREATE TEMP TABLE c8_pgss_a AS
SELECT userid,dbid,queryid,toplevel,stats_since,calls,total_exec_time,
 shared_blks_hit,shared_blks_read,temp_blks_written
FROM public.pg_stat_statements
WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND userid=(SELECT oid FROM pg_roles WHERE rolname=current_user)
 AND toplevel AND query LIKE '%lab_c8_integrador.pedidos_hist%';
-- Ejecutar Q1 tres veces como sentencias independientes (no dentro de DO).
SELECT region,count(*) AS pedidos,sum(total) AS importe
FROM lab_c8_integrador.pedidos_hist WHERE estado='CONFIRMADO' GROUP BY region;
SELECT region,count(*) AS pedidos,sum(total) AS importe
FROM lab_c8_integrador.pedidos_hist WHERE estado='CONFIRMADO' GROUP BY region;
SELECT region,count(*) AS pedidos,sum(total) AS importe
FROM lab_c8_integrador.pedidos_hist WHERE estado='CONFIRMADO' GROUP BY region;
-- Captura final: misma identidad y base.
CREATE TEMP TABLE c8_pgss_b AS
SELECT userid,dbid,queryid,toplevel,stats_since,calls,total_exec_time,
 shared_blks_hit,shared_blks_read,temp_blks_written
FROM public.pg_stat_statements
WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND userid=(SELECT oid FROM pg_roles WHERE rolname=current_user)
 AND toplevel AND query LIKE '%lab_c8_integrador.pedidos_hist%';
SELECT a.stats_reset AS reset_inicio,b.stats_reset AS reset_fin,
 b.dealloc-a.dealloc AS desalojos
FROM c8_pgss_info_a a CROSS JOIN public.pg_stat_statements_info b;
```

Si cambia `stats_reset` o hay desalojos, descartar el intervalo como medición controlada y repetir con menor concurrencia. Solo comparar entradas que existían en ambas capturas y cuyo `stats_since` no cambió:

```sql
SELECT b.queryid,b.calls-a.calls AS llamadas,
 round((b.total_exec_time-a.total_exec_time)::numeric,2) AS delta_ms,
 round(((b.total_exec_time-a.total_exec_time)/NULLIF(b.calls-a.calls,0))::numeric,2) AS media_intervalo_ms,
 b.shared_blks_hit-a.shared_blks_hit AS hits,
 b.shared_blks_read-a.shared_blks_read AS lecturas,
 b.temp_blks_written-a.temp_blks_written AS temporales
FROM c8_pgss_a a JOIN c8_pgss_b b USING(userid,dbid,queryid,toplevel)
WHERE a.stats_since=b.stats_since AND b.calls>a.calls
 AND b.total_exec_time>=a.total_exec_time
ORDER BY delta_ms DESC;
```

Esperar al menos la entrada de Q1 con incremento de tres llamadas si no hubo otra sesión de la misma identidad ejecutando la consulta. Los tiempos son reales del entorno; no imponer valores. Las entradas nuevas o desaparecidas quedan fuera de esta comparación y deben registrarse como limitación.

## Tarea 5. Investigar una consulta y probar una hipótesis

```sql
-- Línea base: el filtro por cliente no contiene la clave de partición.
EXPLAIN (ANALYZE,BUFFERS)
SELECT id_cliente,count(*),sum(total) FROM lab_c8_integrador.pedidos_hist
WHERE id_cliente=1 GROUP BY 1;
-- Crear un índice de prueba y medir el mismo SQL; rollback evita conservarlo.
BEGIN;
CREATE INDEX c8_prueba_cliente_idx ON lab_c8_integrador.pedidos_hist(id_cliente);
EXPLAIN (ANALYZE,BUFFERS)
SELECT id_cliente,count(*),sum(total) FROM lab_c8_integrador.pedidos_hist
WHERE id_cliente=1 GROUP BY 1;
ROLLBACK;
-- Confirmar que el índice experimental no quedó instalado.
SELECT to_regclass('lab_c8_integrador.c8_prueba_cliente_idx');
```

Registrar operador, filas estimadas/reales, bloques, tiempo y coste de creación. Puede usar índices por hoja sin poda por fecha; no prometer mejoras. El índice experimental se elimina al revertir. En 8.5 se evaluarán índices permanentes sobre el DW. Repetir con un filtro temporal si corresponde a una pregunta de negocio distinta, sin comparar como si fuera la misma consulta.

## Resultado esperado y evidencias

- pg_stat_statements activo junto a pgAudit, sin perder TLS ni configuraciones anteriores.
- Top de consultas por tiempo acumulado, promedio y frecuencia; interpretación de bloques y temporales.
- Dos capturas con deltas válidos y sin reinicio global; documentación de concurrencia y desalojos.
- Plan antes/después de una hipótesis de índice, sin dejar objetos experimentales.

**Reto:** identificar una consulta de alto consumo total pero baja latencia promedio y proponer si conviene caché, preagregación o ajuste de frecuencia.

**Diagnóstico:** `must be loaded via shared_preload_libraries`: verificar lista y reinicio; ausencia de métricas: revisar track, compute_query_id, usuario, base y filtros; queryid nulo: comprobar configuración; discrepancias de contadores: revisar reset y desalojos. No ejecutar resets globales. Conservar la extensión para 8.5.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *pg_stat_statements*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/pgstatstatements.html

PostgreSQL Global Development Group. (s. f.-b). *Additional supplied modules*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/contrib.html

PostgreSQL Global Development Group. (s. f.-c). *Packaging related objects into an extension*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/extend-extensions.html

PostgreSQL Global Development Group. (s. f.-d). *Run-time statistics*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/runtime-config-statistics.html

PostgreSQL Global Development Group. (s. f.-e). *Using EXPLAIN*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/using-explain.html

PostgreSQL Global Development Group. (s. f.-f). *ALTER SYSTEM*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/sql-altersystem.html

[⬅️ Anterior](../Practica8-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica8-4/README.md)
