# Capítulo 6 · Optimización de consultas y rendimiento

**Netec · PostgreSQL Avanzado · El Salvador · PostgreSQL 18 · Debian 13**

[⬅️ Capítulo 5](../Capitulo05/README.md) · [Repositorio general](../README.md) · [Comenzar práctica 6.1](Practica6-1/README.md)

## Continuidad
Comercial Andina conserva el ciclo empresarial de pedidos, auditoría y reportes del capítulo 5. Se utiliza `lab_storage`, el clúster principal y un esquema independiente `lab_c6_integrador`. La práctica 6.1 copia los pedidos históricos y genera 200000 pedidos sintéticos y 10000 clientes para pruebas reproducibles. No modifica los datos anteriores.

El tema 5.11 está documentado en el README central del capítulo 5 y su laboratorio correspondiente es `Practica5-5/README.md`. Ambos enlaces se incluyen en la práctica 6.1. Para navegación bidireccional, añadir al final del README de la práctica 5.5 existente: `[Práctica 6.1 ➡️](../../Capitulo06/Practica6-1/README.md)`. En el README central del capítulo 5 se puede añadir `[Capítulo 6 ➡️](../Capitulo06/README.md)`. No se incluyen archivos modificados del capítulo anterior.

## Objetivo general
Diagnosticar y optimizar consultas con evidencia reproducible, seleccionar estrategias de acceso y unión, implementar índices especializados y construir reportes analíticos eficientes sin comprometer la exactitud.

## Laboratorios

| Práctica | Tema | Acceso |
|---|---|---|
| 6.1 | Análisis de Planes de Ejecución con EXPLAIN ANALYZE | [README](Practica6-1/README.md) |
| 6.2 | Optimización mediante estrategias de escaneo y Join | [README](Practica6-2/README.md) |
| 6.3 | Implementación de índices especializados GIN y GIST | [README](Practica6-3/README.md) |
| 6.4 | Optimización de consultas análiticas y reportes | [README](Practica6-4/README.md) |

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

## Mapa de aprendizaje

```mermaid
flowchart LR
 A[Reportes capítulo 5] --> B[6.1 Planes y métricas]
 B --> C[6.2 Escaneos y JOIN]
 C --> D[6.3 GIN y GiST]
 D --> E[6.4 CTE y ventanas]
 E --> F[Reporte validado]
```

## Fundamentos y glosario

| Tema | Conceptos y criterios |
|---|---|
| 6.1 | Planner: estima alternativas; cardinalidad: filas previstas; costo: unidades relativas; EXPLAIN ANALYZE: ejecución medida; BUFFERS: accesos a bloques. |
| 6.2 | Seq Scan: recorrido de tabla; Index Scan: acceso selectivo; Bitmap: agrupa accesos al heap; Index Only: depende de cobertura y visibilidad; Nested Loop, Hash Join y Merge Join: algoritmos de unión. |
| 6.3 | GIN: índice invertido; GiST: marco de búsqueda extensible; clase de operador: define operaciones indexables; recheck: verificación adicional de coincidencias. |
| 6.4 | CTE: resultado nombrado de una sentencia; materialización: cálculo separado; OVER: ventana; PARTITION BY: grupos analíticos; frame: filas consideradas por el cálculo. |

## Consolidación y ejercicio integrador
### Caso empresarial: panel comercial de pedidos urgentes
La gerencia solicita un ranking de clientes web con entregas en junio de 2025. El estudiante debe combinar filtros JSONB, rangos, JOIN, CTE y funciones de ventana. Ejecutar después de las cuatro prácticas.

```sql
EXPLAIN (ANALYZE, BUFFERS)
WITH ventas AS (
 SELECT c.region,c.id_cliente,c.nombre,count(*) AS cantidad,sum(p.total) AS importe
 FROM lab_c6_integrador.pedidos p JOIN lab_c6_integrador.clientes c USING(id_cliente)
 WHERE p.detalle @> '{"canal":"web"}'::jsonb
 AND p.entrega && daterange('2025-06-01','2025-07-01','[)')
 GROUP BY c.region,c.id_cliente,c.nombre
), ranking AS (
 SELECT *,row_number() OVER(PARTITION BY region ORDER BY importe DESC,id_cliente) AS posicion
 FROM ventas
)
SELECT * FROM ranking WHERE posicion<=5 ORDER BY region,posicion;
```

Ejecutar también sin EXPLAIN para observar el reporte. La condición de entrega representa solapamiento, no fecha de creación. El conjunto sintético concentra pedidos web en ciertos clientes y regiones; no se garantiza que aparezcan todas las regiones. Verificar que cada región tenga como máximo cinco filas y que los importes coincidan con la agregación original. Comparar el plan con una variante sin CTE explícita o con una materialización controlada, sin cambiar la semántica.

### Comprobación de conocimientos
- ¿Por qué costo estimado y tiempo real no son equivalentes?
- ¿Cuándo conviene un escaneo secuencial frente a un índice?
- ¿Qué condiciones favorecen cada algoritmo JOIN?
- ¿Qué operadores justifican GIN o GiST?
- ¿Cuándo puede perjudicar la materialización de una CTE?
- ¿Cómo se distingue GROUP BY de una función de ventana?

### Evaluación integradora (100 puntos)

| Criterio | Puntos |
|---|---:|
| Interpretación de planes, filas y buffers | 25 |
| Comparación de escaneos y JOIN | 25 |
| Selección y evaluación de índices | 25 |
| Exactitud y rendimiento del reporte analítico | 25 |

### Resumen y cierre
Optimizar significa medir, formular una hipótesis, cambiar una variable, volver a medir y verificar la igualdad de resultados. Los índices no siempre mejoran consultas amplias; los JOIN dependen de distribución y recursos; las CTE y ventanas aportan expresividad pero pueden exigir memoria y ordenamiento. Las vistas materializadas requieren una política de frescura y mantenimiento.

### Limpieza opcional al finalizar todo el capítulo
No se requiere limpieza para continuar el curso. Si se necesita liberar espacio, revisar primero los objetos y dependencias del esquema; conservar las evidencias. No se proporciona un DROP CASCADE automático para evitar eliminar dependencias ajenas.

```sql
SELECT schemaname,tablename FROM pg_tables WHERE schemaname='lab_c6_integrador';
SELECT pg_size_pretty(sum(pg_total_relation_size(relid))) AS espacio_tablas
FROM pg_stat_user_tables WHERE schemaname='lab_c6_integrador';
```

## Referencias bibliográficas (APA 7)
PostgreSQL Global Development Group. (s. f.-a). *GIN indexes*. https://www.postgresql.org/docs/18/gin.html

PostgreSQL Global Development Group. (s. f.-b). *GiST indexes*. https://www.postgresql.org/docs/18/gist.html

PostgreSQL Global Development Group. (s. f.-c). *Index-only scans and covering indexes*. https://www.postgresql.org/docs/18/indexes-index-only-scans.html

PostgreSQL Global Development Group. (s. f.-d). *Using EXPLAIN*. https://www.postgresql.org/docs/18/using-explain.html

PostgreSQL Global Development Group. (s. f.-e). *Window functions*. https://www.postgresql.org/docs/18/functions-window.html

PostgreSQL Global Development Group. (s. f.-f). *WITH queries (common table expressions)*. https://www.postgresql.org/docs/18/queries-with.html

[⬅️ Capítulo 5](../Capitulo05/README.md) · [Volver a práctica 6.1](Practica6-1/README.md)
