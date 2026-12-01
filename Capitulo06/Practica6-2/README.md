# Práctica 6.2. Optimización mediante estrategias de escaneo y Join

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica6-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica6-3/README.md)

## Objetivo
Comparar escaneos y algoritmos JOIN según selectividad, índices y recursos.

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

## Tarea 1. Estrategias de escaneo
Reutilizar los 200.000 pedidos y el índice de cliente de la práctica 6.1.

```sql
SELECT count(*) FROM lab_c6_integrador.pedidos;
-- Filtro amplio: normalmente Seq Scan.
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM lab_c6_integrador.pedidos WHERE estado='CONFIRMADO';
-- Filtro selectivo: índice de cliente.
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM lab_c6_integrador.pedidos WHERE id_cliente=42;
-- Rango intermedio: candidato a Bitmap Heap Scan.
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM lab_c6_integrador.pedidos WHERE id_cliente BETWEEN 100 AND 500;
-- Índice de cobertura para una consulta concreta.
CREATE INDEX c6_pedidos_cobertura ON lab_c6_integrador.pedidos(id_cliente) INCLUDE(total);
```

Ejecutar VACUUM fuera de BEGIN y con autocommit.

```sql
VACUUM (ANALYZE) lab_c6_integrador.pedidos;
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_cliente,total FROM lab_c6_integrador.pedidos WHERE id_cliente=42;
```

Index Only Scan puede aparecer si el índice cubre las columnas y el mapa de visibilidad permite evitar accesos al heap. Revisar `Heap Fetches`. El planificador puede elegir otra ruta válida.
## Tarea 2. Comparar JOIN

```sql
-- Unión selectiva: candidato a Nested Loop.
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.nombre,p.total FROM lab_c6_integrador.clientes c
JOIN lab_c6_integrador.pedidos p USING(id_cliente) WHERE c.id_cliente=42;
-- Unión amplia: candidato a Hash Join.
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.region,sum(p.total) FROM lab_c6_integrador.clientes c
JOIN lab_c6_integrador.pedidos p USING(id_cliente) GROUP BY c.region;
```

Nested Loop repite el acceso interno; Hash Join construye una estructura hash para igualdad; Merge Join recorre entradas ordenadas. Para comparar alternativas, usar la misma consulta y cambios locales, nunca ALTER SYSTEM.

```sql
BEGIN;
SET LOCAL enable_hashjoin=off;
SET LOCAL enable_nestloop=off;
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.region,sum(p.total) FROM lab_c6_integrador.clientes c
JOIN lab_c6_integrador.pedidos p USING(id_cliente) GROUP BY c.region;
ROLLBACK;
-- Comparar con preferencia por hash.
BEGIN;
SET LOCAL enable_mergejoin=off;
SET LOCAL enable_nestloop=off;
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.region,sum(p.total) FROM lab_c6_integrador.clientes c
JOIN lab_c6_integrador.pedidos p USING(id_cliente) GROUP BY c.region;
ROLLBACK;
```

Los parámetros desalientan estrategias; no garantizan un operador específico. Revisar Sort Method, Hash Batches, memoria y bloques temporales si aparecen.
## Tarea 3. Validación funcional

```sql
SELECT count(*) AS filas, sum(p.total) AS importe
FROM lab_c6_integrador.clientes c JOIN lab_c6_integrador.pedidos p USING(id_cliente);
SELECT count(*) AS filas, sum(total) AS importe FROM lab_c6_integrador.pedidos;
```

Ambas consultas deben devolver 200000 filas contabilizadas y el mismo importe. No confundir filas de salida del agregado con filas procesadas por sus nodos hijos.
## Validación y reto
Registrar los operadores observados, costos, buffers y tiempos. Comparar filtros selectivos y amplios. Justificar si mantener ambos índices de cliente compensa el costo de escritura y almacenamiento; no eliminarlos durante el laboratorio.

## Evidencias y diagnóstico
Registrar consulta, operador, filas estimadas y reales, tiempo de ejecución, buffers y conclusión. Repetir mediciones con condiciones comparables.

| Consulta | Plan observado | Filas reales | Tiempo ms | Shared hit/read | Conclusión |
|---|---|---:|---:|---|---|
| Antes | | | | | |
| Después | | | | | |

Si aparece 42P01, revisar la práctica anterior; 42501 indica permisos insuficientes; 25P02 requiere ROLLBACK si la transacción está abortada. No repetir CREATE sin comprobar objetos existentes. No modificar configuración global ni eliminar datos anteriores.

[⬅️ Anterior](../Practica6-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica6-3/README.md)
