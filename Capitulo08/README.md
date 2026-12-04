# Capítulo 8 · Particionamiento y Extensiones Especiales

**Netec · PostgreSQL Avanzado · El Salvador · PostgreSQL 18 · Debian 13**

[⬅️ Capítulo 7](../Capitulo07/README.md) · [Práctica 7.6](../Capitulo07/Practica7-6/README.md) · [Repositorio general](../README.md) · [Comenzar práctica 8.1](Practica8-1/README.md)

## Continuidad

Comercial Andina consolidó sus reportes en C6 y protegió sus datos en C7. La práctica 7.6, **Diseño de Controles de Seguridad y Cumplimiento**, dejó la matriz `lab_c7_integrador.controles`, las tablas `clientes` y `pedidos`, las políticas RLS, los roles de ventas, pgAudit, TLS y las evidencias de seguridad. C8 no presupone que todos los controles estén verificados: consulta su estado y conserva los resultados reales.

El punto de partida es la copia autorizada C7, derivada de C6. La carga original contiene 10.000 clientes, 200.000 pedidos y 180.000 confirmados; si cambió, prevalecen los conteos y conciliaciones observados. No se recrean registros para forzar cifras. El capítulo usa **la misma base `lab_storage`**, el contenedor `postgres-ca-debian13-lab`, el clúster principal 18/main, puerto interno 5432 y puerto anfitrión 55432 si sigue publicado. No se modifica Compose, Dockerfile ni entrypoint.

La presentación C8 propone `lab_c8_integrador`, `lab_c8_fdw` y `lab_c8_dw`; se conservan esos nombres. Se agrega `lab_c8_origen` para simular un origen FDW por loopback dentro de `lab_storage`, sin crear una segunda base. La práctica 8.1 crea una foto particionada desde C7 (en vez de leer directamente C6), 8.2 integra metas regionales sintéticas, 8.3 mide consultas, 8.4 carga el DW desde la foto y las metas, y 8.5 publica indicadores. Se omiten nombres de clientes en C8 por minimización de datos. No se concede acceso global a los roles regionales C7. El catálogo de productos de ejemplo no se relaciona artificialmente con los pedidos.

**Navegación bidireccional:** la práctica 8.1 enlaza a `../../Capitulo07/Practica7-6/README.md`. Para completar la navegación, añadir al encabezado y cierre del README 7.6 (sin quitar su enlace de consolidación C7):

```markdown
[Capítulo 8 · Práctica 8.1 ➡️](../../Capitulo08/Practica8-1/README.md)
```

En el README general C7 puede añadirse `[Capítulo 8 ➡️](../Capitulo08/README.md)`. Extraer `Capitulo08` al mismo nivel que `Capitulo07`. El paquete del capítulo contiene únicamente seis README; no hay scripts ni archivos auxiliares. El README 7.6 actualizado se entrega por separado para facilitar el enlace inverso sin sustituir el resto del capítulo 7. Si el repositorio contiene cambios posteriores, incorporar solo el enlace, no sobrescribirlos.

## Objetivo general

Implementar particionamiento declarativo, integración federada, diagnóstico con extensiones y arquitectura dimensional en PostgreSQL 18, optimizando reportes históricos y publicando indicadores con exactitud, trazabilidad, control de acceso y frescura verificables.

## Laboratorios

| Práctica | Tema | Duración sugerida | Acceso |
|---|---|---:|---|
| 8.1 | Implementación de Particionamiento Declarativo | 75–90 min | [README](Practica8-1/README.md) |
| 8.2 | Integración de Datos mediante postgres_fdw | 75–90 min | [README](Practica8-2/README.md) |
| 8.3 | Diagnóstico de Rendimiento con pg_stat_statements | 60–75 min | [README](Practica8-3/README.md) |
| 8.4 | Diseño de un Data Warehouse en PostgreSQL | 90–105 min | [README](Practica8-4/README.md) |
| 8.5 | Optimización de Consultas Analíticas e Indicadores | 90–105 min | [README](Practica8-5/README.md) |

Tiempo estimado total: 390–465 minutos (6 h 30 min–7 h 45 min), sin descansos ni resolución de incidencias. Ajustar a la agenda del instructor. La práctica 8.5 cubre los subtemas teóricos 8.5 y 8.6.

## Preparación común

Desde PowerShell, entrar al contenedor existente:

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

```bash
# Dentro del contenedor: identificar el clúster principal.
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

```sql
SELECT current_database(),current_setting('server_version'),pg_is_in_recovery();
SELECT to_regclass('lab_c7_integrador.clientes'),
       to_regclass('lab_c7_integrador.pedidos'),
       to_regclass('lab_c7_integrador.controles');
SELECT codigo,estado FROM lab_c7_integrador.controles ORDER BY codigo;
SHOW ssl;
SHOW shared_preload_libraries;
```

Esperar `lab_storage`, 18.x, `false`, tres objetos existentes y configuración C7 conservada. Si faltan, completar las prácticas previas. En DBeaver, usar conexión existente y CA TLS de C7. No ejecutar comandos Bash o metacomandos psql en DBeaver. Autocommit salvo transacciones explícitas; las temporales y variables psql requieren la misma sesión. Los ejemplos de creación son para primera ejecución. No borrar esquemas para repetir; revisar objetos y continuar desde el último punto válido.

Las prácticas requieren administrador autorizado para crear roles, configurar HBA, extensiones y extraer una foto global. Mantener una sesión local de recuperación, respaldar archivos de configuración, coordinar reinicios y no ejecutar en producción. Las pruebas de autorización se realizan con roles sin superusuario. Los ejemplos no sustituyen la revisión de seguridad, ni acreditan certificación ISO o cumplimiento NIST.

## Mapa de aprendizaje

```mermaid
flowchart LR
 A[7.6 Matriz y datos protegidos] --> B[8.1 Particiones]
 B --> C[8.2 FDW]
 C --> D[8.3 Diagnóstico]
 B --> E[8.4 DW]
 C --> E
 D --> F[8.5 Optimización y KPI]
 E --> F
 F --> G[Conciliación y publicación]
```

## Fundamentos y glosario

| Subtema | Conceptos y criterios |
|---|---|
| 8.1 Particionamiento Declarativo | RANGE, LIST, HASH, límites, DEFAULT, poda, índices locales, PK compuesta y retención. |
| 8.2 Foreign Data Wrappers (FDW) | Wrapper, servidor, mapeo, tabla foránea, Remote SQL, pushdown, TLS y permisos remotos. |
| 8.3 Ecosistema de Extensiones PostgreSQL | Disponibilidad, compatibilidad, CREATE EXTENSION, precarga, pg_stat_statements, métricas y ventanas de observación. |
| 8.4 Modelado y Diseño de Arquitecturas de Data Warehouse con PostgreSQL | OLTP/OLAP, grano, dimensiones, hechos, claves sustitutas, SCD1, ETL, staging y conciliación. |
| 8.5 Optimización de Consultas Analíticas para Reportes Históricos | EXPLAIN ANALYZE BUFFERS, selectividad, B-tree, BRIN, estadísticas, preagregación y comparación reproducible. |
| 8.6 Generación de Indicadores y Tableros Agregados | KPI, ticket ponderado, GROUPING SETS, ventanas, materialización, refresco, frescura y autorización. |

## Dependencias y objetos acumulativos

| Práctica | Reutiliza | Conserva para la siguiente |
|---|---|---|
| 8.1 | C7 clientes, pedidos, controles; comparación C6 | `lab_c8_integrador.clientes`, `pedidos_hist`, hojas mensuales, DEFAULT |
| 8.2 | Foto C8.1 y TLS C7 | `lab_c8_origen.productos`, `metas_region`, `lab_c8_fdw` tablas foráneas, servidor `c8_origen`, roles FDW |
| 8.3 | C8.1, configuración C7 y FDW | pg_stat_statements activo junto a pgAudit; evidencias de métricas y planes |
| 8.4 | Foto C8.1 y metas FDW | `lab_c8_dw.dim_cliente`, `dim_fecha`, `fact_pedido`, `meta_region`, `cargas`, rol `c8_bi_global` |
| 8.5 | DW y pg_stat_statements | Índice parcial, estadísticas, vistas KPI, materializaciones, `publicaciones`, `v_frescura` y permisos |

## Criterios de implementación y limitaciones

- La poda depende de predicados compatibles; particionar no garantiza menor tiempo ni escalado entre servidores.
- FDW depende de disponibilidad y permisos remotos; la simulación loopback no representa latencia de producción. No almacenar credenciales en Git.
- pg_stat_statements agrega métricas; no reemplaza auditoría ni proporciona un historial de cada ejecución. No reiniciar estadísticas globales.
- El modelo DW conserva grano pedido; las metas región/mes se unen después de agregar. SCD1 no conserva versiones históricas de región.
- Medir planes con los mismos filtros y datos; comparar tiempos, buffers y exactitud. No inventar mejoras ni imponer operadores.
- Las materializaciones no heredan automáticamente RLS y no se actualizan solas. Publicar únicamente a BI global autorizado, con fecha de corte y evidencia.

## Consolidación y ejercicio integrador

### Caso empresarial: reporte histórico de gerencia

Ejecutar al finalizar 8.5 desde la sesión administrativa. Comercial Andina solicita comprobar que los indicadores provienen de la foto autorizada, que la carga está conciliada y que el acceso regional de C7 sigue aislado. No modificar datos.

```sql
-- 1. Inventario de objetos finales y extensiones.
SELECT to_regclass('lab_c8_integrador.pedidos_hist'),
       to_regclass('lab_c8_fdw.metas_region'),
       to_regclass('lab_c8_dw.fact_pedido'),
       to_regclass('lab_c8_dw.mv_kpi_mensual'),
       to_regclass('lab_c8_dw.mv_kpi_tendencia');
SELECT extname,extversion FROM pg_extension
WHERE extname IN ('pgaudit','pgcrypto','postgres_fdw','pg_stat_statements');
-- 2. Conciliar totales de las cuatro capas.
WITH c7 AS (SELECT count(*) AS n,sum(total) AS importe FROM lab_c7_integrador.pedidos WHERE estado='CONFIRMADO'),
 c8 AS (SELECT count(*) AS n,sum(total) AS importe FROM lab_c8_integrador.pedidos_hist WHERE estado='CONFIRMADO'),
 dw AS (SELECT count(*) AS n,sum(total) AS importe FROM lab_c8_dw.fact_pedido WHERE estado='CONFIRMADO'),
 kpi AS (SELECT sum(pedidos) AS n,sum(importe) AS importe FROM lab_c8_dw.mv_kpi_mensual)
SELECT 'C7' AS capa,* FROM c7 UNION ALL SELECT 'C8',* FROM c8
UNION ALL SELECT 'DW',* FROM dw UNION ALL SELECT 'KPI',* FROM kpi;
-- 3. Comparación exacta de los agregados mensuales C7 y tablero.
WITH fuente AS (
 SELECT region,date_trunc('month',fecha)::date AS mes,count(*) AS pedidos,sum(total) AS importe
 FROM lab_c7_integrador.pedidos WHERE estado='CONFIRMADO' GROUP BY 1,2
), tablero AS (SELECT region,mes,pedidos,importe FROM lab_c8_dw.mv_kpi_mensual)
(SELECT * FROM fuente EXCEPT ALL SELECT * FROM tablero)
UNION ALL
(SELECT * FROM tablero EXCEPT ALL SELECT * FROM fuente);
-- 4. Frescura y acceso autorizado.
SET ROLE c8_bi_global;
SELECT * FROM lab_c8_dw.v_frescura;
SELECT region,mes,pedidos,importe,ranking,cumplimiento_pct
FROM lab_c8_dw.mv_kpi_tendencia ORDER BY mes,ranking,region LIMIT 20;
RESET ROLE;
-- 5. Confirmar aislamiento C7 y ausencia de acceso global regional.
SET ROLE c7_ventas_norte;
SELECT count(*) AS filas_ajenas FROM lab_c7_integrador.pedidos WHERE region<>'Norte';
RESET ROLE;
SELECT has_table_privilege('c7_ventas_norte','lab_c8_dw.mv_kpi_mensual','SELECT') AS vendedor_global,
 has_table_privilege('c8_bi_global','lab_c8_dw.fact_pedido','SELECT') AS bi_detalle;
SHOW shared_preload_libraries;
SHOW pgaudit.log;
```

Esperar 180.000 confirmados por capa y mismos importes si la foto original no cambió; cero diferencias de agregados, cero filas ajenas y permisos `false,false`. Si C7 cambió desde la foto, no sincronizar a ciegas: documentar diferencia de versión, conciliar C8/DW/KPI y acordar una nueva extracción. `ultimo_lote_publicado` debe ser verdadero después de un refresco validado. La presencia de una extensión o configuración no demuestra por sí sola la eficacia del control: conservar las pruebas reales de C7 y C8.

### Evidencias y evaluación

| Criterio | Evidencia | Puntos |
|---|---|---:|
| Particionamiento | Árbol, conteos, límites, prueba DEFAULT y planes con/sin poda | 20 |
| Integración FDW | TLS, Remote SQL, permisos y conciliación de metas sin secretos | 20 |
| Diagnóstico | Capturas válidas, deltas, interpretación y plan de hipótesis | 15 |
| DW | Modelo, grano, carga repetible, registro de lote y conciliación | 25 |
| Optimización e indicadores | Planes, fórmulas, materialización, frescura, ACL y conciliación final | 20 |
| **Total** | | **100** |

Registrar fecha, versión, consulta, resultado observado, interpretación, diferencias y acción correctiva. No incluir contraseñas, claves, textos sensibles ni datos personales. Si una prueba no se ejecutó, indicar pendiente; no marcarla aprobada. Los valores de tiempo y tamaño deben provenir de la ejecución real.

### Comprobación de conocimientos

1. ¿Por qué una PK particionada por fecha debe incluir fecha y qué implica para id_pedido?
2. ¿Cómo se comprueba qué particiones se podaron y por qué un índice no garantiza poda?
3. ¿Qué distingue FDW de ETL y replicación? ¿Qué muestra Remote SQL?
4. ¿Por qué total_exec_time y mean_exec_time pueden ordenar las consultas de forma diferente?
5. ¿Por qué unir una meta mensual directamente a pedidos multiplica la meta?
6. ¿Qué requisitos tiene REFRESH MATERIALIZED VIEW CONCURRENTLY y cómo se controla la frescura?
7. ¿Por qué RLS del origen no protege automáticamente un agregado materializado global?

**Respuestas orientativas:** 1. La unicidad se verifica por hojas y la clave de partición debe formar parte de la restricción; id solo no queda garantizado globalmente. 2. EXPLAIN y límites/predicados compatibles; la poda usa límites. 3. FDW consulta remoto, ETL copia/transforma, replicación mantiene copias según su mecanismo; Remote SQL muestra trabajo delegado. 4. El total depende de frecuencia y latencia. 5. Granos distintos; agregar antes de unir. 6. Vista poblada e índice único apropiado, refresco validado y registro de lote/fecha. 7. La materialización almacena resultados y requiere sus propias ACL y reglas de publicación.

## Cierre y conservación

No eliminar esquemas, particiones, roles ni extensiones al terminar. Las pruebas temporales se revierten; los objetos finales se conservan para el capítulo siguiente. La cuenta FDW y su secreto deben rotarse o deshabilitarse cuando termine su uso autorizado; si se deshabilita antes de futuras cargas, reaprovisionar con el instructor. Mantener respaldos de configuración y registrar cambios de HBA/precarga. No restaurar archivos antiguos sobre cambios posteriores sin revisión. Los capítulos 6 y 7 permanecen como fuente y evidencia de continuidad.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Table partitioning*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/ddl-partitioning.html

PostgreSQL Global Development Group. (s. f.-b). *postgres_fdw*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/postgres-fdw.html

PostgreSQL Global Development Group. (s. f.-c). *pg_stat_statements*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/pgstatstatements.html

PostgreSQL Global Development Group. (s. f.-d). *Additional supplied modules*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/contrib.html

PostgreSQL Global Development Group. (s. f.-e). *Constraints*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/ddl-constraints.html

PostgreSQL Global Development Group. (s. f.-f). *Using EXPLAIN*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/using-explain.html

PostgreSQL Global Development Group. (s. f.-g). *Planner statistics*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/planner-stats.html

PostgreSQL Global Development Group. (s. f.-h). *BRIN indexes*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/brin.html

PostgreSQL Global Development Group. (s. f.-i). *Window functions*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/functions-window.html

PostgreSQL Global Development Group. (s. f.-j). *Materialized views*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/rules-materializedviews.html

PostgreSQL Global Development Group. (s. f.-k). *REFRESH MATERIALIZED VIEW*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/sql-refreshmaterializedview.html

PostgreSQL Global Development Group. (s. f.-l). *Row security policies*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/ddl-rowsecurity.html

Kimball, R., & Ross, M. (2013). *The data warehouse toolkit: The definitive guide to dimensional modeling* (3rd ed.). Wiley.

[⬅️ Capítulo 7](../Capitulo07/README.md) · [Comenzar práctica 8.1 ➡️](Practica8-1/README.md)
