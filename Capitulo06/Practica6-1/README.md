# Práctica 6.1. Análisis de Planes de Ejecución con EXPLAIN ANALYZE

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../../Capitulo05/Practica5-5/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica6-2/README.md)

Continuidad temática: [5.11 Optimización de reportes mediante vistas y tablas físicas](../../Capitulo05/README.md#511-optimización-de-reportes-mediante-vistas-y-tablas-físicas). El laboratorio correspondiente en el paquete anterior es la práctica 5.5.

## Objetivo
Interpretar costos, cardinalidad, tiempos y buffers para detectar cuellos de botella.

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

## Tarea 1. Preparar el modelo empresarial
Comercial Andina necesita reducir la latencia de consultas de pedidos. Se conserva una copia de los pedidos del capítulo 5 y se crea una carga sintética independiente para obtener mediciones comparables. Ejecutar la preparación una sola vez; si el esquema existe, revisar sus objetos antes de continuar.

```sql
BEGIN;
CREATE SCHEMA lab_c6_integrador;
-- Copia de continuidad, sin modificar el origen ni sus triggers.
CREATE TABLE lab_c6_integrador.pedidos_hist AS
SELECT id_pedido, cliente, total, estado, fecha
FROM lab_c5_integrador.pedidos;
CREATE TABLE lab_c6_integrador.clientes (
 id_cliente integer PRIMARY KEY,
 nombre text NOT NULL,
 region text NOT NULL
);
INSERT INTO lab_c6_integrador.clientes
SELECT g, 'Cliente ' || g, (ARRAY['Centro','Norte','Sur','Occidente'])[1+(g%4)]
FROM generate_series(1,10000) AS g;
CREATE TABLE lab_c6_integrador.pedidos (
 id_pedido bigint PRIMARY KEY,
 id_cliente integer NOT NULL REFERENCES lab_c6_integrador.clientes,
 total numeric(12,2) NOT NULL,
 estado text NOT NULL,
 fecha date NOT NULL,
 detalle jsonb NOT NULL,
 descripcion text NOT NULL,
 entrega daterange NOT NULL
);
-- 200.000 pedidos deterministas: 20 por cliente, fechas de 2025.
INSERT INTO lab_c6_integrador.pedidos
SELECT g, 1+((g-1)%10000), 10000+(g%1000)*100,
 CASE WHEN g%10=0 THEN 'PENDIENTE' ELSE 'CONFIRMADO' END,
 DATE '2025-01-01'+(g%365),
 jsonb_build_object('canal', CASE WHEN g%100=0 THEN 'web' ELSE 'tienda' END,
                    'prioridad', CASE WHEN g%100=0 THEN 'alta' ELSE 'normal' END),
 CASE WHEN g%100=0 THEN 'Pedido urgente portátil' ELSE 'Pedido comercial estándar' END,
 daterange(DATE '2025-01-01'+(g%365), DATE '2025-01-01'+(g%365)+3,'[)')
FROM generate_series(1,200000) AS g;
COMMIT;
ANALYZE lab_c6_integrador.clientes;
ANALYZE lab_c6_integrador.pedidos;
SELECT count(*) FROM lab_c6_integrador.pedidos; -- 200000
SELECT count(*) FROM lab_c6_integrador.pedidos_hist; -- depende del capítulo 5
```

## Tarea 2. Interpretar el plan estimado y real

```sql
-- EXPLAIN no ejecuta la consulta.
EXPLAIN SELECT * FROM lab_c6_integrador.pedidos WHERE id_cliente=42;
-- ANALYZE sí ejecuta; BUFFERS muestra accesos a bloques.
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM lab_c6_integrador.pedidos WHERE id_cliente=42;
```

Esperar 20 filas y normalmente Seq Scan o Parallel Seq Scan antes de indexar. `cost` no representa milisegundos; `actual time` sí. `rows` real es un promedio por loop; `loops` indica ejecuciones. `shared hit` indica bloques encontrados en buffers compartidos y `read` bloques cargados en ellos (no necesariamente desde disco físico).

```sql
-- Revisar estadísticas utilizadas por el planificador.
SELECT attname, n_distinct, most_common_vals, most_common_freqs
FROM pg_stats WHERE schemaname='lab_c6_integrador' AND tablename='pedidos'
AND attname IN ('estado','id_cliente');
-- Contrastar filtro poco selectivo: 180000 filas.
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM lab_c6_integrador.pedidos WHERE estado='CONFIRMADO';
```

## Tarea 3. Comparación antes y después

```sql
CREATE INDEX c6_pedidos_cliente ON lab_c6_integrador.pedidos(id_cliente);
ANALYZE lab_c6_integrador.pedidos;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM lab_c6_integrador.pedidos WHERE id_cliente=42;
SELECT count(*) FROM lab_c6_integrador.pedidos WHERE id_cliente=42; -- 20
```

Es probable un Index Scan o Bitmap Heap Scan. Repetir cada medición tres veces, registrar primera ejecución y mediana de las siguientes; no vaciar cachés del servidor. Comparar el mismo SQL y verificar igualdad de resultados. EXPLAIN ANALYZE sobre DML modifica datos; aquí solo se usan SELECT.
## Validación y reto
Comparar estimaciones y filas reales de ambos filtros. Explicar por qué el índice puede no convenir para el 90 % de las filas. Conservar el índice para la práctica 6.2.

## Evidencias y diagnóstico
Registrar consulta, operador, filas estimadas y reales, tiempo de ejecución, buffers y conclusión. Repetir mediciones con condiciones comparables.

| Consulta | Plan observado | Filas reales | Tiempo ms | Shared hit/read | Conclusión |
|---|---|---:|---:|---|---|
| Antes | | | | | |
| Después | | | | | |

Si aparece 42P01, revisar la práctica anterior; 42501 indica permisos insuficientes; 25P02 requiere ROLLBACK si la transacción está abortada. No repetir CREATE sin comprobar objetos existentes. No modificar configuración global ni eliminar datos anteriores.

[⬅️ Anterior](../../Capitulo05/Practica5-5/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica6-2/README.md)
