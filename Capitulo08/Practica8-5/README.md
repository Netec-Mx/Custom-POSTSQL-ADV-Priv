# Práctica 8.5. Optimización de Consultas Analíticas e Indicadores

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica8-4/README.md) · [Índice](../README.md) · [Siguiente ➡️](../README.md#consolidación-y-ejercicio-integrador)

## Objetivo

Optimizar reportes históricos y publicar indicadores agregados con medición reproducible, conciliación, control de frescura y permisos de consumo.

Duración sugerida: 90–105 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[DW conciliado] --> B[Medición base]
 B --> C[Índices y estadísticas]
 C --> D[Indicadores y ventanas]
 D --> E[Materialización y refresco]
 E --> F[Seguridad y evidencias]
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

La gerencia requiere ventas confirmadas, número de pedidos, ticket promedio, participación regional, variación mensual y cumplimiento de metas. El tablero debe ser exacto, reproducible y disponible para un rol global autorizado. La práctica integra los temas 8.5 y 8.6; no crea una práctica 8.6 adicional.

| Concepto | Aplicación |
|---|---|
| B-tree | Rangos y filtros selectivos; coste de almacenamiento y mantenimiento. |
| BRIN | Resume bloques; útil en tablas grandes con correlación física y filtros por rango. |
| Índice parcial | Indexa un subconjunto, por ejemplo confirmados; el predicado debe ser compatible. |
| Estadísticas extendidas | Ayudan a estimar relaciones entre columnas; no garantizan mejoras. |
| Vista materializada | Guarda resultados, no se actualiza automáticamente; refresco no incremental nativo. |
| KPI | Medida con fórmula, grano, filtro, unidad, propietario y fecha de corte. |
| Ventanas | Ranking, acumulados y LAG sin reducir filas; LAG observa la fila anterior, no necesariamente el mes anterior. |
| Conciliación | Comparación de resultados antes/después, incluyendo multiplicidad con EXCEPT ALL. |

## Tarea 1. Establecer una línea base reproducible

```sql
SELECT * FROM lab_c8_dw.cargas ORDER BY id_carga DESC LIMIT 1;
SELECT min(fecha),max(fecha) FROM lab_c8_dw.fact_pedido;
-- Capturar un intervalo real de un mes; en DBeaver usar literales equivalentes.
SELECT date_trunc('month',min(fecha))::date AS desde,
 (date_trunc('month',min(fecha))+interval '1 month')::date AS hasta
FROM lab_c8_dw.fact_pedido
\gset
-- Guardar el resultado de referencia en la sesión, no en el repositorio.
CREATE TEMP TABLE c8_reporte_base AS
SELECT c.region,date_trunc('month',f.fecha)::date AS mes,
 count(*) AS pedidos,sum(f.total) AS importe
FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
WHERE f.estado='CONFIRMADO' AND f.fecha>=:'desde'::date AND f.fecha<:'hasta'::date
GROUP BY 1,2;
EXPLAIN (ANALYZE,BUFFERS)
SELECT c.region,date_trunc('month',f.fecha)::date AS mes,
 count(*) AS pedidos,sum(f.total) AS importe
FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
WHERE f.estado='CONFIRMADO' AND f.fecha>=:'desde'::date AND f.fecha<:'hasta'::date
GROUP BY 1,2;
```

Conservar misma conexión y mismos parámetros para Tarea 2. En DBeaver, omitir `\gset` y reemplazar variables por fechas observadas. Medir varias ejecuciones con caché comparable; registrar tiempos reales, filas, buffers, operadores y condiciones de carga. `EXPLAIN ANALYZE` ejecuta la consulta; aquí solo se usa SELECT.

## Tarea 2. Evaluar índices y estadísticas

```sql
-- Revisar selectividad y correlación física antes de decidir.
SELECT estado,count(*) FROM lab_c8_dw.fact_pedido GROUP BY estado;
SELECT attname,n_distinct,correlation FROM pg_stats
WHERE schemaname='lab_c8_dw' AND tablename='fact_pedido' AND attname IN ('fecha','estado');
-- Índice parcial orientado al reporte; INCLUDE permite cubrir total.
CREATE INDEX c8_fact_confirmado_fecha_idx ON lab_c8_dw.fact_pedido(fecha,cliente_sk)
INCLUDE(total) WHERE estado='CONFIRMADO';
CREATE STATISTICS lab_c8_dw.c8_fact_estado_fecha_stats (dependencies,mcv)
ON estado,fecha FROM lab_c8_dw.fact_pedido;
ANALYZE lab_c8_dw.fact_pedido;
EXPLAIN (ANALYZE,BUFFERS)
SELECT c.region,date_trunc('month',f.fecha)::date AS mes,
 count(*) AS pedidos,sum(f.total) AS importe
FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
WHERE f.estado='CONFIRMADO' AND f.fecha>=:'desde'::date AND f.fecha<:'hasta'::date
GROUP BY 1,2;
-- Comprobar que el ajuste no cambió el resultado.
WITH actual AS (
 SELECT c.region,date_trunc('month',f.fecha)::date AS mes,
 count(*) AS pedidos,sum(f.total) AS importe
 FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
 WHERE f.estado='CONFIRMADO' AND f.fecha>=:'desde'::date AND f.fecha<:'hasta'::date
 GROUP BY 1,2
)
(SELECT * FROM actual EXCEPT ALL SELECT * FROM c8_reporte_base)
UNION ALL
(SELECT * FROM c8_reporte_base EXCEPT ALL SELECT * FROM actual);
-- Tamaños reales de índices y uso acumulado.
SELECT indexrelname,pg_size_pretty(pg_relation_size(indexrelid)) AS tamano,idx_scan
FROM pg_stat_user_indexes WHERE schemaname='lab_c8_dw' AND relname='fact_pedido';
```

Esperar cero diferencias. El 90% confirmado de la carga original puede hacer poco selectivo el índice parcial por estado; la fecha puede aportar selectividad. No afirmar que siempre se usará Index Only Scan: depende de visibilidad, coste y datos. Las estadísticas extendidas pueden ayudar a ciertas estimaciones; no resuelven todas las correlaciones ni joins.

### Experimento BRIN reversible

```sql
BEGIN;
CREATE INDEX c8_fact_brin_prueba ON lab_c8_dw.fact_pedido USING BRIN(fecha)
WITH(pages_per_range=32);
EXPLAIN (ANALYZE,BUFFERS)
SELECT count(*),sum(total) FROM lab_c8_dw.fact_pedido
WHERE fecha>=:'desde'::date AND fecha<:'hasta'::date;
SELECT pg_size_pretty(pg_relation_size('lab_c8_dw.c8_fact_brin_prueba')) AS brin;
ROLLBACK;
```

Para comparar, ejecutar el mismo SELECT con EXPLAIN antes de crear BRIN. El planificador puede preferir B-tree o escaneo secuencial; BRIN puede ser poco eficaz si las fechas están dispersas físicamente. No forzar un plan como prueba de mejora. Conservar el índice parcial y estadísticas para evaluación posterior; si no aportan valor, documentar una propuesta de retirada, no borrar sin autorización.

## Tarea 3. Definir indicadores y vistas analíticas

| Indicador | Fórmula / criterio |
|---|---|
| Pedidos confirmados | COUNT(*) al grano pedido, estado CONFIRMADO. |
| Ventas | SUM(total) de pedidos confirmados; no equivale a ingreso contable reconocido. |
| Ticket promedio | SUM(total)/COUNT(*), no promedio simple de tickets regionales. |
| Participación | Importe regional / importe global del mismo mes × 100. |
| Variación mensual | (importe actual - anterior)/anterior × 100; NULL si no hay base o base cero. |
| Cumplimiento de meta | Importe / meta del mismo grano región/mes × 100; NULL sin meta positiva. |

```sql
-- Una fila por región y mes con actividad confirmada, como en la presentación.
CREATE VIEW lab_c8_dw.v_kpi_mensual AS
SELECT c.region,date_trunc('month',f.fecha)::date AS mes,
 count(*) AS pedidos,sum(f.total) AS importe,
 sum(f.total)/NULLIF(count(*),0) AS ticket_promedio
FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
WHERE f.estado='CONFIRMADO' GROUP BY 1,2;
-- Calendario continuo por región: permite representar meses sin actividad.
CREATE VIEW lab_c8_dw.v_kpi_tendencia AS
WITH meses AS (
 SELECT DISTINCT date_trunc('month',fecha)::date AS mes FROM lab_c8_dw.dim_fecha
), regiones AS (SELECT DISTINCT region FROM lab_c8_dw.dim_cliente),
 serie AS (
 SELECT r.region,m.mes,coalesce(k.pedidos,0) AS pedidos,
 coalesce(k.importe,0) AS importe,k.ticket_promedio,t.meta
 FROM regiones r CROSS JOIN meses m
 LEFT JOIN lab_c8_dw.v_kpi_mensual k ON k.region=r.region AND k.mes=m.mes
 LEFT JOIN lab_c8_dw.meta_region t ON t.region=r.region AND t.mes=m.mes
), ventana AS (
 SELECT *,lag(importe) OVER(PARTITION BY region ORDER BY mes) AS anterior,
 sum(importe) OVER(PARTITION BY region ORDER BY mes ROWS UNBOUNDED PRECEDING) AS acumulado,
 sum(importe) OVER(PARTITION BY mes) AS total_mes,
 rank() OVER(PARTITION BY mes ORDER BY importe DESC) AS ranking
 FROM serie
)
SELECT region,mes,pedidos,importe,ticket_promedio,meta,anterior,acumulado,ranking,
 round(100*importe/NULLIF(total_mes,0),2) AS participacion_pct,
 round(100*(importe-anterior)/NULLIF(anterior,0),2) AS variacion_pct,
 round(100*importe/NULLIF(meta,0),2) AS cumplimiento_pct
FROM ventana;
SELECT * FROM lab_c8_dw.v_kpi_tendencia ORDER BY mes,ranking,region;
```

Los meses sin pedidos tienen cero ventas y cero pedidos, ticket NULL. El primer mes no tiene anterior. Si falta una meta, el cumplimiento es NULL. El calendario se limita al rango de la foto y las regiones existentes en dimensiones; no significa que un mes parcial sea un mes completo. RANK conserva empates y puede saltar posiciones. Las participaciones redondeadas pueden no sumar exactamente 100%.

### Agregaciones a distintos niveles

```sql
-- GROUPING identifica subtotales sin confundir NULL con una región real.
SELECT region,mes,GROUPING(region) AS total_regiones,GROUPING(mes) AS total_meses,
 sum(pedidos) AS pedidos,sum(importe) AS importe,
 sum(importe)/NULLIF(sum(pedidos),0) AS ticket_ponderado
FROM lab_c8_dw.v_kpi_mensual
GROUP BY GROUPING SETS((region,mes),(mes),(region),())
ORDER BY total_regiones,total_meses,mes,region;
```

No sumar todas las filas de este resultado: contiene totales y subtotales que se solapan. El ticket ponderado se calcula a partir de importes y cantidades, no con AVG(ticket_promedio).

## Tarea 4. Materializar, refrescar y registrar frescura

```sql
CREATE MATERIALIZED VIEW lab_c8_dw.mv_kpi_mensual AS
SELECT * FROM lab_c8_dw.v_kpi_mensual;
-- CONCURRENTLY exige vista poblada e índice UNIQUE válido sobre columnas,
-- sin predicado ni expresión, que cubra todas las filas.
CREATE UNIQUE INDEX c8_mv_kpi_region_mes ON lab_c8_dw.mv_kpi_mensual(region,mes);
CREATE MATERIALIZED VIEW lab_c8_dw.mv_kpi_tendencia AS
SELECT * FROM lab_c8_dw.v_kpi_tendencia;
CREATE UNIQUE INDEX c8_mv_tendencia_region_mes ON lab_c8_dw.mv_kpi_tendencia(region,mes);
CREATE TABLE lab_c8_dw.publicaciones (
 id_publicacion bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 id_carga bigint NOT NULL REFERENCES lab_c8_dw.cargas(id_carga),
 publicado_en timestamptz NOT NULL,fecha_maxima_fuente date NOT NULL,
 filas_mensual bigint NOT NULL,filas_tendencia bigint NOT NULL
);
```

En una ventana sin cargas concurrentes, ejecutar el siguiente bloque. Los refrescos y el registro se confirman juntos; si falla una comprobación, revertir. No publicar un nuevo lote mientras se está refrescando. `CONCURRENTLY` permite lecturas durante el refresco, pero consume recursos y solo admite un refresco simultáneo por vista. No es incremental.

```sql
BEGIN;
REFRESH MATERIALIZED VIEW CONCURRENTLY lab_c8_dw.mv_kpi_mensual;
REFRESH MATERIALIZED VIEW CONCURRENTLY lab_c8_dw.mv_kpi_tendencia;
DO $$ BEGIN
 IF EXISTS((SELECT * FROM lab_c8_dw.v_kpi_mensual EXCEPT ALL SELECT * FROM lab_c8_dw.mv_kpi_mensual)
 UNION ALL (SELECT * FROM lab_c8_dw.mv_kpi_mensual EXCEPT ALL SELECT * FROM lab_c8_dw.v_kpi_mensual))
 OR EXISTS((SELECT * FROM lab_c8_dw.v_kpi_tendencia EXCEPT ALL SELECT * FROM lab_c8_dw.mv_kpi_tendencia)
 UNION ALL (SELECT * FROM lab_c8_dw.mv_kpi_tendencia EXCEPT ALL SELECT * FROM lab_c8_dw.v_kpi_tendencia))
 THEN RAISE EXCEPTION 'Tablero no conciliado'; END IF;
END $$;
INSERT INTO lab_c8_dw.publicaciones(id_carga,publicado_en,fecha_maxima_fuente,filas_mensual,filas_tendencia)
SELECT id_carga,clock_timestamp(),(SELECT max(fecha) FROM lab_c8_dw.fact_pedido),
 (SELECT count(*) FROM lab_c8_dw.mv_kpi_mensual),
 (SELECT count(*) FROM lab_c8_dw.mv_kpi_tendencia)
FROM lab_c8_dw.cargas ORDER BY id_carga DESC LIMIT 1;
COMMIT;
-- Publicar metadatos de frescura sin exponer el registro completo de ETL.
CREATE VIEW lab_c8_dw.v_frescura AS
SELECT p.id_carga,p.publicado_en,p.fecha_maxima_fuente,c.fin AS fin_carga,
 (p.id_carga=(SELECT max(id_carga) FROM lab_c8_dw.cargas)) AS ultimo_lote_publicado
FROM lab_c8_dw.publicaciones p JOIN lab_c8_dw.cargas c USING(id_carga)
ORDER BY p.id_publicacion DESC LIMIT 1;
SELECT * FROM lab_c8_dw.v_frescura;
```

La fecha máxima del hecho no equivale al momento de extracción ni al último refresco; mostrar las tres referencias cuando corresponda. Si se vuelve a ejecutar ETL, `ultimo_lote_publicado` será falso hasta refrescar y validar. Las vistas materializadas pueden contener resultados antiguos aunque la consulta base sea correcta.

## Tarea 5. Conciliar y publicar solo a BI global autorizado

```sql
-- Comparar cantidades e importes con hechos y con la foto de C8.1.
WITH base AS (
 SELECT count(*) AS pedidos,sum(total) AS importe FROM lab_c8_dw.fact_pedido WHERE estado='CONFIRMADO'
), tablero AS (
 SELECT sum(pedidos) AS pedidos,sum(importe) AS importe FROM lab_c8_dw.mv_kpi_mensual
), origen AS (
 SELECT count(*) AS pedidos,sum(total) AS importe FROM lab_c8_integrador.pedidos_hist WHERE estado='CONFIRMADO'
)
SELECT b.pedidos AS hechos,t.pedidos AS tablero,o.pedidos AS origen,
 b.importe AS importe_hechos,t.importe AS importe_tablero,o.importe AS importe_origen,
 b.pedidos IS NOT DISTINCT FROM t.pedidos AND b.importe IS NOT DISTINCT FROM t.importe
 AND b.pedidos IS NOT DISTINCT FROM o.pedidos AND b.importe IS NOT DISTINCT FROM o.importe AS coincide
FROM base b CROSS JOIN tablero t CROSS JOIN origen o;
-- Medir la consulta lógica frente a la materializada, mismo resultado.
EXPLAIN (ANALYZE,BUFFERS) SELECT * FROM lab_c8_dw.v_kpi_mensual ORDER BY region,mes;
EXPLAIN (ANALYZE,BUFFERS) SELECT * FROM lab_c8_dw.mv_kpi_mensual ORDER BY region,mes;
-- Solo agregados aprobados y metadatos de frescura.
GRANT SELECT ON lab_c8_dw.mv_kpi_mensual,lab_c8_dw.mv_kpi_tendencia,lab_c8_dw.v_frescura TO c8_bi_global;
SET ROLE c8_bi_global;
SELECT region,mes,pedidos,importe,round(ticket_promedio,2) AS ticket,
 cumplimiento_pct,ranking FROM lab_c8_dw.mv_kpi_tendencia ORDER BY mes,ranking,region;
SELECT * FROM lab_c8_dw.v_frescura;
RESET ROLE;
-- No conceder agregados globales a vendedores C7; materializar no hereda RLS.
SELECT has_table_privilege('c7_ventas_norte','lab_c8_dw.mv_kpi_mensual','SELECT') AS vendedor,
 has_table_privilege('c8_bi_global','lab_c8_dw.fact_pedido','SELECT') AS detalle,
 has_table_privilege('c8_bi_global','lab_c8_dw.mv_kpi_mensual','SELECT') AS agregado;
```

Esperar `coincide=true`, 180.000 confirmados si la foto original no cambió, y permisos `false,false,true`. Los agregados pueden revelar información de grupos pequeños; en producción evaluar supresión de celdas, reglas de divulgación y acceso por región. No conceder el rol global a usuarios regionales. Verificar además las políticas de C7:

```sql
SET ROLE c7_ventas_norte;
SELECT count(*) AS ajenos FROM lab_c7_integrador.pedidos WHERE region<>'Norte';
RESET ROLE;
SHOW pgaudit.log;
SHOW shared_preload_libraries;
```

Esperar cero filas ajenas y configuración de auditoría conservada. Prueba negativa separada: `BEGIN; SET LOCAL ROLE c7_ventas_norte; SELECT * FROM lab_c8_dw.mv_kpi_mensual;` debe fallar con 42501; ejecutar `ROLLBACK;`. Repetir para `c8_bi_global` consultando `fact_pedido`. No cambiar permisos para hacer pasar pruebas negativas.

## Tarea 6. Evaluar rendimiento y operación del tablero

```sql
-- Consultar estadísticas acumuladas de la sesión/identidad de laboratorio.
SELECT queryid,calls,round(total_exec_time::numeric,2) AS total_ms,
 round(mean_exec_time::numeric,2) AS media_ms,shared_blks_read,temp_blks_written,
 left(query,120) AS consulta
FROM public.pg_stat_statements
WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND userid=(SELECT oid FROM pg_roles WHERE rolname=current_user)
 AND query LIKE '%lab_c8_dw.%'
ORDER BY total_exec_time DESC LIMIT 10;
SELECT pg_size_pretty(pg_total_relation_size('lab_c8_dw.fact_pedido')) AS hechos,
 pg_size_pretty(pg_total_relation_size('lab_c8_dw.mv_kpi_mensual')) AS mensual,
 pg_size_pretty(pg_total_relation_size('lab_c8_dw.mv_kpi_tendencia')) AS tendencia;
```

Si PGSS está en otro esquema, adaptar `public.` como en 8.3. Medir refresco con `\timing on` en psql o cronómetro de DBeaver, registrando duración real. Usar capturas y deltas de 8.3 para comparar ventanas, no reset global. El tablero reduce trabajo de lectura a costa de almacenamiento y refresco; justificar periodicidad según SLA, carga y frescura. No programar un job externo en este paquete; documentar cuándo se ejecutaría y cómo se comprobaría su éxito.

## Resultado esperado y evidencias

- Planes y métricas antes/después, índice parcial y estadísticas evaluados, BRIN experimental revertido.
- Indicadores con fórmulas, grano, filtros y tratamiento de ceros/NULL documentados.
- Vistas y materializaciones conciliadas; ranking, variación, acumulados y metas regionales.
- Registro de publicación con lote, fecha máxima de fuente y frescura verificable.
- Pruebas de acceso global autorizado, denegación de detalle y conservación de RLS/pgAudit.
- Conclusión técnica basada en mediciones, no en porcentajes de mejora inventados.

**Reto:** proponer un SLA de frescura de una hora y diseñar el procedimiento de carga, validación, refresco, alertas y recuperación ante fallo. Explicar cuándo conviene una tabla resumen incremental frente a una vista materializada. No crear automatizaciones ni cambiar datos de C7.

**Diagnóstico:** `cannot refresh materialized view concurrently` exige vista poblada e índice único apropiado; si hay diferencias, revisar filtro, grano, cambios concurrentes y refresco; si no hay mejora, revisar selectividad, correlación y buffers; si falta un mes, revisar calendario y ventana. No borrar el DW al terminar: conservarlo para los siguientes capítulos.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Using EXPLAIN*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/using-explain.html

PostgreSQL Global Development Group. (s. f.-b). *Partial indexes*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/indexes-partial.html

PostgreSQL Global Development Group. (s. f.-c). *BRIN indexes*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/brin.html

PostgreSQL Global Development Group. (s. f.-d). *Planner statistics*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/planner-stats.html

PostgreSQL Global Development Group. (s. f.-e). *Materialized views*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/rules-materializedviews.html

PostgreSQL Global Development Group. (s. f.-f). *REFRESH MATERIALIZED VIEW*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/sql-refreshmaterializedview.html

PostgreSQL Global Development Group. (s. f.-g). *Window functions*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/functions-window.html

PostgreSQL Global Development Group. (s. f.-h). *GROUPING SETS, CUBE, and ROLLUP*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/queries-table-expressions.html

[⬅️ Anterior](../Practica8-4/README.md) · [Índice](../README.md) · [Siguiente ➡️](../README.md#consolidación-y-ejercicio-integrador)
