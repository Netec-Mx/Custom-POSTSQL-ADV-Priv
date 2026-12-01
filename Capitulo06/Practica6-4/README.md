# Práctica 6.4. Optimización de consultas análiticas y reportes

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica6-3/README.md) · [Índice](../README.md) · [Siguiente ➡️](../README.md#consolidación-y-ejercicio-integrador)

## Objetivo
Construir reportes con CTE y ventanas y contrastar rendimiento y exactitud.

Duración sugerida: 60 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Pedidos] --> B[Medición inicial] --> C[Optimización] --> D[Validación] --> E[Evidencia]
```

## Preparación común
Desde PowerShell, entrar al contenedor existente. No modificar Compose, Dockerfile ni entrypoint.

```bash
docker exec -it -u root postgres-ca-debian13-lab bash
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

En DBeaver usar la conexión existente a `localhost:55432` y `lab_storage`, si ese puerto sigue publicado. Ejecutar los bloques SQL en orden, con autocommit, salvo transacciones explícitas. Los comandos de terminal no se ejecutan en el editor SQL.

```sql
SELECT current_database(), current_setting('server_version'), pg_is_in_recovery();
SELECT to_regclass('lab_c5_integrador.pedidos');
```

Confirmar `lab_storage`, versión 18 y `false`. Si falta la tabla del capítulo 5, completar ese laboratorio antes de continuar. Trabajar únicamente en el clúster principal. No eliminar objetos entre prácticas. Los planes y tiempos dependen del entorno; no se prometen porcentajes de mejora.

## Tarea 1. Reporte comercial con CTE
Comercial Andina requiere totales mensuales, ranking regional y evolución de ventas confirmadas. Reutilizar las tablas anteriores.

```sql
WITH mensual AS (
 SELECT c.region,date_trunc('month',p.fecha)::date AS mes,
        count(*) AS cantidad,sum(p.total) AS importe
 FROM lab_c6_integrador.pedidos p JOIN lab_c6_integrador.clientes c USING(id_cliente)
 WHERE p.estado='CONFIRMADO' GROUP BY 1,2
)
SELECT * FROM mensual ORDER BY region,mes;
```

Esperar hasta 48 combinaciones región/mes. La CTE organiza la lógica; no implica almacenamiento persistente.
## Tarea 2. Materialización y filtros

```sql
-- Comparar exactamente el mismo resultado con ambas variantes.
EXPLAIN (ANALYZE, BUFFERS)
WITH base AS MATERIALIZED (
 SELECT id_cliente,total,estado FROM lab_c6_integrador.pedidos
)
SELECT sum(total) FROM base WHERE id_cliente=42 AND estado='CONFIRMADO';
EXPLAIN (ANALYZE, BUFFERS)
WITH base AS NOT MATERIALIZED (
 SELECT id_cliente,total,estado FROM lab_c6_integrador.pedidos
)
SELECT sum(total) FROM base WHERE id_cliente=42 AND estado='CONFIRMADO';
```

La primera variante puede procesar las 200000 filas antes del filtro; la segunda permite integrar el filtro en el plan y aprovechar el índice. Una CTE no recursiva, sin efectos laterales y referenciada una vez suele integrarse por defecto. No generalizar el resultado a CTE recursivas o volátiles.
## Tarea 3. Window Functions

```sql
CREATE VIEW lab_c6_integrador.v_reporte_mensual AS
WITH mensual AS (
 SELECT c.region,date_trunc('month',p.fecha)::date AS mes,
        count(*) AS cantidad,sum(p.total) AS importe
 FROM lab_c6_integrador.pedidos p JOIN lab_c6_integrador.clientes c USING(id_cliente)
 WHERE p.estado='CONFIRMADO' GROUP BY 1,2
)
SELECT region,mes,cantidad,importe,
 rank() OVER (PARTITION BY mes ORDER BY importe DESC) AS ranking,
 sum(importe) OVER (PARTITION BY region ORDER BY mes
 ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS acumulado,
 lag(importe) OVER (PARTITION BY region ORDER BY mes) AS mes_anterior
FROM mensual;
SELECT *, importe-mes_anterior AS variacion
FROM lab_c6_integrador.v_reporte_mensual ORDER BY region,mes;
```

RANK conserva empates; LAG devuelve NULL en la primera fila de cada región; el acumulado reinicia por región. Las ventanas no reducen filas por sí mismas.
## Tarea 4. Medir y optimizar el reporte

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM lab_c6_integrador.v_reporte_mensual ORDER BY region,mes;
-- Continuidad con el tema 5.11: precalcular un reporte frecuente.
CREATE MATERIALIZED VIEW lab_c6_integrador.mv_reporte_mensual AS
SELECT * FROM lab_c6_integrador.v_reporte_mensual;
CREATE UNIQUE INDEX c6_mv_region_mes ON lab_c6_integrador.mv_reporte_mensual(region,mes);
ANALYZE lab_c6_integrador.mv_reporte_mensual;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM lab_c6_integrador.mv_reporte_mensual ORDER BY region,mes;
-- Actualización explícita: medir también el costo del refresco.
REFRESH MATERIALIZED VIEW CONCURRENTLY lab_c6_integrador.mv_reporte_mensual;
-- Comparación bidireccional: debe devolver cero filas.
(SELECT * FROM lab_c6_integrador.v_reporte_mensual
 EXCEPT ALL SELECT * FROM lab_c6_integrador.mv_reporte_mensual)
UNION ALL
(SELECT * FROM lab_c6_integrador.mv_reporte_mensual
 EXCEPT ALL SELECT * FROM lab_c6_integrador.v_reporte_mensual);
```

Ejecutar sin escrituras concurrentes para comparar una misma versión lógica. La materializada mejora potencialmente la lectura a cambio de frescura, espacio y refresco.
## Validación y reto

```sql
SELECT sum(cantidad),sum(importe) FROM lab_c6_integrador.v_reporte_mensual;
SELECT count(*),sum(total) FROM lab_c6_integrador.pedidos WHERE estado='CONFIRMADO';
```

Ambas consultas deben contabilizar 180000 pedidos y el mismo importe. Añadir promedio móvil de tres filas mensuales con `AVG(importe) OVER (PARTITION BY region ORDER BY mes ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)`. Explicar la diferencia entre filas y meses calendario cuando existen meses ausentes.

## Evidencias y diagnóstico
Registrar consulta, operador, filas estimadas y reales, tiempo de ejecución, buffers y conclusión. Repetir mediciones con condiciones comparables.

| Consulta | Plan observado | Filas reales | Tiempo ms | Shared hit/read | Conclusión |
|---|---|---:|---:|---|---|
| Antes | | | | | |
| Después | | | | | |

Si aparece 42P01, revisar la práctica anterior; 42501 indica permisos insuficientes; 25P02 requiere ROLLBACK si la transacción está abortada. No repetir CREATE sin comprobar objetos existentes. No modificar configuración global ni eliminar datos anteriores.

[⬅️ Anterior](../Practica6-3/README.md) · [Índice](../README.md) · [Siguiente ➡️](../README.md#consolidación-y-ejercicio-integrador)
