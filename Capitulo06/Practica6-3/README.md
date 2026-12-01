# Práctica 6.3. Implementación de índices especializados GIN y GIST

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica6-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica6-4/README.md)

## Objetivo
Implementar GIN y GiST y medir su efecto en búsquedas complejas.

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

## Tarea 1. GIN para JSONB
Comercial Andina necesita localizar pedidos urgentes por canal y atributos. Medir antes de crear índices.

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_pedido FROM lab_c6_integrador.pedidos WHERE detalle @> '{"canal":"web"}'::jsonb;
-- GIN predeterminado jsonb_ops admite contención y existencia de claves.
CREATE INDEX c6_pedidos_json ON lab_c6_integrador.pedidos USING gin(detalle);
ANALYZE lab_c6_integrador.pedidos;
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_pedido FROM lab_c6_integrador.pedidos WHERE detalle @> '{"canal":"web"}'::jsonb;
SELECT count(*) FROM lab_c6_integrador.pedidos WHERE detalle @> '{"canal":"web"}'::jsonb; -- 2000
```

GIN relaciona elementos con identificadores de filas. `jsonb_path_ops` es una alternativa para ciertos operadores de contención y jsonpath, pero no admite los operadores de existencia de claves.
## Tarea 2. GIN para texto completo

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_pedido FROM lab_c6_integrador.pedidos
WHERE to_tsvector('spanish',descripcion) @@ plainto_tsquery('spanish','urgente');
CREATE INDEX c6_pedidos_texto ON lab_c6_integrador.pedidos
USING gin(to_tsvector('spanish',descripcion));
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_pedido FROM lab_c6_integrador.pedidos
WHERE to_tsvector('spanish',descripcion) @@ plainto_tsquery('spanish','urgente');
SELECT count(*) FROM lab_c6_integrador.pedidos
WHERE to_tsvector('spanish',descripcion) @@ plainto_tsquery('spanish','urgente'); -- 2000
```

La expresión y configuración lingüística de la consulta deben coincidir con las del índice.
## Tarea 3. GiST para rangos de entrega

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_pedido FROM lab_c6_integrador.pedidos
WHERE entrega && daterange('2025-06-15','2025-06-16','[)');
-- GiST soporta solapamiento de rangos sin extensiones adicionales.
CREATE INDEX c6_pedidos_entrega ON lab_c6_integrador.pedidos USING gist(entrega);
ANALYZE lab_c6_integrador.pedidos;
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_pedido FROM lab_c6_integrador.pedidos
WHERE entrega && daterange('2025-06-15','2025-06-16','[)');
SELECT count(*) FROM lab_c6_integrador.pedidos
WHERE entrega && daterange('2025-06-15','2025-06-16','[)');
```

Esperar pedidos cuyas ventanas de entrega incluyen el 15 de junio. GiST es un marco extensible de búsqueda; las capacidades dependen de la clase de operador. Revisar `Recheck Cond` y filas descartadas si aparecen.
## Tarea 4. Costos de almacenamiento y uso

```sql
SELECT indexrelname, idx_scan, pg_size_pretty(pg_relation_size(indexrelid)) AS espacio
FROM pg_stat_user_indexes WHERE schemaname='lab_c6_integrador' AND relname='pedidos'
ORDER BY indexrelname;
```

Las estadísticas de uso pueden actualizarse con retraso. No reiniciar contadores globales. Los índices añaden espacio y mantenimiento en escrituras.
## Validación y reto
Comparar las tres búsquedas antes y después, registrar filas y buffers. Probar `detalle ? 'canal'` (todas las filas contienen la clave) y explicar por qué un índice puede no ser seleccionado. Conservar los índices para el ejercicio final.

## Evidencias y diagnóstico
Registrar consulta, operador, filas estimadas y reales, tiempo de ejecución, buffers y conclusión. Repetir mediciones con condiciones comparables.

| Consulta | Plan observado | Filas reales | Tiempo ms | Shared hit/read | Conclusión |
|---|---|---:|---:|---|---|
| Antes | | | | | |
| Después | | | | | |

Si aparece 42P01, revisar la práctica anterior; 42501 indica permisos insuficientes; 25P02 requiere ROLLBACK si la transacción está abortada. No repetir CREATE sin comprobar objetos existentes. No modificar configuración global ni eliminar datos anteriores.

[⬅️ Anterior](../Practica6-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica6-4/README.md)
