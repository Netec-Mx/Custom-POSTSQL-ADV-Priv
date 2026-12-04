# Práctica 8.4. Diseño de un Data Warehouse en PostgreSQL

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica8-3/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica8-5/README.md)

## Objetivo

Diseñar un Data Warehouse dimensional al grano de pedido, cargar dimensiones y hechos desde C8.1 y metas desde FDW, conciliando integridad, exactitud y trazabilidad.

Duración sugerida: 90–105 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Pedidos particionados] --> C[Staging]
 B[Metas FDW] --> C
 C --> D[Dimensiones cliente y fecha]
 D --> E[Hechos y metas]
 E --> F[Conciliación y lote]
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

La gerencia requiere un histórico de ventas por mes y región que no dependa de consultar directamente las tablas operativas ni de una conexión FDW en cada reporte. Se crea `lab_c8_dw`, en la misma base. El grano es **una fila por pedido**; la dimensión cliente conserva únicamente id y región. La dimensión fecha es continua entre las fechas mínima y máxima de los pedidos. El catálogo FDW de productos no se une a los hechos: no existe id_producto en el origen. Las metas regionales tienen grano región/mes y se mantienen separadas para evitar multiplicarlas al unir con pedidos individuales.

| Concepto | Aplicación |
|---|---|
| OLTP / OLAP | Operaciones transaccionales frente a análisis histórico y agregaciones. |
| Grano | Define qué representa cada fila; determina claves y medidas. |
| Hecho | Evento medible: pedido, importe, estado y fecha. |
| Dimensión | Contexto descriptivo: cliente/región y calendario. |
| Clave sustituta | Identificador interno estable, independiente de la clave natural. |
| SCD tipo 1 | Sobrescribe atributos; una región nueva puede reasignar historia. Tipo 2 conserva versiones, fuera de este laboratorio. |
| ETL | Extraer, transformar, cargar y conciliar; el lote debe ser reproducible. |
| Staging | Área intermedia para validar antes de publicar. |

```mermaid
erDiagram
 DIM_CLIENTE ||--o{ FACT_PEDIDO : cliente_sk
 DIM_FECHA ||--o{ FACT_PEDIDO : fecha
 DIM_CLIENTE {
  bigint cliente_sk PK
  bigint id_cliente UK
  text region
 }
 DIM_FECHA {
  date fecha PK
  int anio
  int mes
 }
 FACT_PEDIDO {
  bigint id_pedido PK
  bigint cliente_sk FK
  date fecha FK
  numeric total
  text estado
 }
 META_REGION {
  text region PK
  date mes PK
  numeric meta
 }
```

`META_REGION` se une solo al agregado regional/mensual. No se crea FK a una dimensión de región porque en este modelo la región es atributo de cliente; un diseño empresarial puede normalizarla como dimensión conformada. La tabla de hechos no se particiona aquí para demostrar una PK global por pedido y comparar con el padre de 8.1. Si crece, evaluar particionamiento y sus restricciones.

## Tarea 1. Preparar estructuras y privilegios

```sql
SELECT to_regclass('lab_c8_integrador.pedidos_hist'),
       to_regclass('lab_c8_integrador.clientes'),
       to_regclass('lab_c8_fdw.metas_region');
BEGIN;
CREATE SCHEMA lab_c8_dw;
REVOKE ALL ON SCHEMA lab_c8_dw FROM PUBLIC;
CREATE TABLE lab_c8_dw.dim_cliente (
 cliente_sk bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 id_cliente bigint NOT NULL UNIQUE,
 region text NOT NULL
);
CREATE TABLE lab_c8_dw.dim_fecha (
 fecha date PRIMARY KEY,
 anio integer NOT NULL,
 mes integer NOT NULL CHECK(mes BETWEEN 1 AND 12)
);
CREATE TABLE lab_c8_dw.fact_pedido (
 id_pedido bigint PRIMARY KEY,
 cliente_sk bigint NOT NULL REFERENCES lab_c8_dw.dim_cliente(cliente_sk),
 fecha date NOT NULL REFERENCES lab_c8_dw.dim_fecha(fecha),
 total numeric(12,2) NOT NULL CHECK(total>=0),
 estado text NOT NULL
);
CREATE INDEX c8_fact_fecha_idx ON lab_c8_dw.fact_pedido(fecha);
CREATE INDEX c8_fact_cliente_idx ON lab_c8_dw.fact_pedido(cliente_sk);
CREATE TABLE lab_c8_dw.meta_region (
 region text NOT NULL,mes date NOT NULL,
 meta numeric(18,2) NOT NULL CHECK(meta>=0),
 PRIMARY KEY(region,mes),CHECK(mes=date_trunc('month',mes)::date)
);
-- Trazabilidad: registrar solo lotes que completaron la conciliación.
CREATE TABLE lab_c8_dw.cargas (
 id_carga bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 inicio timestamptz NOT NULL,fin timestamptz NOT NULL,
 fuente text NOT NULL,filas bigint NOT NULL,importe numeric NOT NULL,
 metas bigint NOT NULL,ejecutor name NOT NULL,
 CHECK(fin>=inicio)
);
-- Rol de consumo global: no es un vendedor ni un rol de carga.
CREATE ROLE c8_bi_global NOLOGIN NOSUPERUSER NOBYPASSRLS;
GRANT USAGE ON SCHEMA lab_c8_dw TO c8_bi_global;
-- No conceder SELECT en hechos/dimensiones ni USAGE en los esquemas de origen.
COMMIT;
```

Los índices sobre FK ayudan en joins y ciertas operaciones de mantenimiento; PostgreSQL no crea automáticamente índices en columnas referenciantes. El propietario administrador realiza ETL en el laboratorio; en producción usar un rol de carga dedicado con acceso explícito a una extracción aprobada, no un superusuario.

## Tarea 2. Extraer y validar en staging

Ejecutar Tareas 2 y 3 en la misma conexión y transacción. La fuente C8.1 es una foto estable. La conexión FDW tiene su propia transacción remota: no se presupone una instantánea distribuida única; coordinar una ventana sin cambios en metas y pedidos. No escribir en la fuente remota durante la carga.

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ;
CREATE TEMP TABLE c8_lote_inicio ON COMMIT DROP AS SELECT clock_timestamp() AS inicio;
CREATE TEMP TABLE c8_stg_cliente ON COMMIT DROP AS
SELECT id_cliente,region FROM lab_c8_integrador.clientes;
CREATE TEMP TABLE c8_stg_pedido ON COMMIT DROP AS
SELECT id_pedido,id_cliente,region,fecha,total,estado FROM lab_c8_integrador.pedidos_hist;
-- Usar el mapeo del rol FDW, no las credenciales del administrador.
SET LOCAL ROLE c8_fdw_consulta;
CREATE TEMP TABLE c8_stg_meta ON COMMIT DROP AS
SELECT region,mes,meta FROM lab_c8_fdw.metas_region;
RESET ROLE;
-- Reglas de calidad: abortar antes de cargar si no se cumplen.
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM c8_stg_pedido) THEN RAISE EXCEPTION 'Sin pedidos'; END IF;
 IF EXISTS(SELECT id_pedido FROM c8_stg_pedido GROUP BY id_pedido HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Grano pedido duplicado'; END IF;
 IF EXISTS(SELECT 1 FROM c8_stg_pedido p LEFT JOIN c8_stg_cliente c
 ON c.id_cliente=p.id_cliente AND c.region=p.region WHERE c.id_cliente IS NULL)
 THEN RAISE EXCEPTION 'Cliente/región no conciliado'; END IF;
 IF EXISTS(SELECT 1 FROM c8_stg_meta WHERE region IS NULL OR mes IS NULL OR meta IS NULL OR meta<0)
 OR EXISTS(SELECT region,mes FROM c8_stg_meta GROUP BY 1,2 HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Meta inválida o duplicada'; END IF;
END $$;
SELECT count(*) AS pedidos,sum(total) AS importe FROM c8_stg_pedido;
SELECT count(*) AS metas FROM c8_stg_meta;
```

Si falla, ROLLBACK; corregir la causa en el entorno autorizado, no desactivar restricciones. El calendario se deriva de los límites reales. No copiar nombres ni otros datos personales.

## Tarea 3. Cargar dimensiones, hechos y metas de forma repetible

```sql
-- Dimensión cliente SCD1: preservar cliente_sk si ya existe.
INSERT INTO lab_c8_dw.dim_cliente(id_cliente,region)
SELECT id_cliente,region FROM c8_stg_cliente WHERE true
ON CONFLICT(id_cliente) DO UPDATE SET region=EXCLUDED.region
WHERE lab_c8_dw.dim_cliente.region IS DISTINCT FROM EXCLUDED.region;
-- Calendario continuo, incluye días sin actividad.
INSERT INTO lab_c8_dw.dim_fecha(fecha,anio,mes)
SELECT d::date,extract(year FROM d)::int,extract(month FROM d)::int
FROM generate_series((SELECT min(fecha)::timestamp FROM c8_stg_pedido),
 (SELECT max(fecha)::timestamp FROM c8_stg_pedido),interval '1 day') AS g(d)
ON CONFLICT(fecha) DO NOTHING;
-- Un pedido por fila, resolver clave sustituta de cliente.
INSERT INTO lab_c8_dw.fact_pedido(id_pedido,cliente_sk,fecha,total,estado)
SELECT p.id_pedido,c.cliente_sk,p.fecha,p.total,p.estado
FROM c8_stg_pedido p JOIN lab_c8_dw.dim_cliente c USING(id_cliente) WHERE true
ON CONFLICT(id_pedido) DO UPDATE SET cliente_sk=EXCLUDED.cliente_sk,
 fecha=EXCLUDED.fecha,total=EXCLUDED.total,estado=EXCLUDED.estado
WHERE (lab_c8_dw.fact_pedido.cliente_sk,lab_c8_dw.fact_pedido.fecha,
       lab_c8_dw.fact_pedido.total,lab_c8_dw.fact_pedido.estado)
 IS DISTINCT FROM (EXCLUDED.cliente_sk,EXCLUDED.fecha,EXCLUDED.total,EXCLUDED.estado);
-- Captura local de metas: no consultar FDW en cada tablero.
INSERT INTO lab_c8_dw.meta_region(region,mes,meta)
SELECT region,mes,meta FROM c8_stg_meta WHERE true
ON CONFLICT(region,mes) DO UPDATE SET meta=EXCLUDED.meta
WHERE lab_c8_dw.meta_region.meta IS DISTINCT FROM EXCLUDED.meta;
-- Conciliar bidireccionalmente los datos, no solo los conteos.
DO $$ BEGIN
 IF EXISTS(
  (SELECT id_pedido,id_cliente,region,fecha,total,estado FROM c8_stg_pedido
   EXCEPT ALL SELECT f.id_pedido,c.id_cliente,c.region,f.fecha,f.total,f.estado
   FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk))
  UNION ALL
  (SELECT f.id_pedido,c.id_cliente,c.region,f.fecha,f.total,f.estado
   FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
   EXCEPT ALL SELECT id_pedido,id_cliente,region,fecha,total,estado FROM c8_stg_pedido)
 ) THEN RAISE EXCEPTION 'Hechos no conciliados; revisar bajas o cambios'; END IF;
 IF EXISTS(
  (SELECT * FROM c8_stg_meta EXCEPT ALL SELECT * FROM lab_c8_dw.meta_region)
  UNION ALL
  (SELECT * FROM lab_c8_dw.meta_region EXCEPT ALL SELECT * FROM c8_stg_meta)
 ) THEN RAISE EXCEPTION 'Metas no conciliadas'; END IF;
END $$;
-- Solo después de validar, registrar el lote en la misma transacción.
INSERT INTO lab_c8_dw.cargas(inicio,fin,fuente,filas,importe,metas,ejecutor)
SELECT i.inicio,clock_timestamp(),'C8 pedidos_hist + FDW metas_region',
 (SELECT count(*) FROM c8_stg_pedido),(SELECT sum(total) FROM c8_stg_pedido),
 (SELECT count(*) FROM c8_stg_meta),current_user FROM c8_lote_inicio i;
COMMIT;
ANALYZE lab_c8_dw.dim_cliente;
ANALYZE lab_c8_dw.dim_fecha;
ANALYZE lab_c8_dw.fact_pedido;
ANALYZE lab_c8_dw.meta_region;
```

La carga es repetible sobre la misma foto: volver a ejecutar Tareas 2 y 3 no duplica hechos, dimensiones ni metas, aunque crea un nuevo registro de lote. Las bajas de origen no se eliminan automáticamente: la conciliación aborta si quedan hechos/metas sobrantes; definir política de baja, retención e historial antes de modificar el diseño. Las dimensiones pueden conservar miembros sin hechos. SCD1 reatribuye la región histórica si se cambia el atributo; la foto C8.1 permanece estable en este ejercicio.

## Tarea 4. Verificar modelo, calidad y seguridad

```sql
SELECT count(*) AS clientes FROM lab_c8_dw.dim_cliente;
SELECT min(fecha),max(fecha),count(*) AS dias FROM lab_c8_dw.dim_fecha;
SELECT count(*) AS pedidos,count(*) FILTER(WHERE estado='CONFIRMADO') AS confirmados,
 sum(total) AS importe FROM lab_c8_dw.fact_pedido;
SELECT * FROM lab_c8_dw.cargas ORDER BY id_carga DESC LIMIT 3;
-- Integridad referencial: deben ser cero las filas sin dimensión.
SELECT count(*) AS huerfanos FROM lab_c8_dw.fact_pedido f
LEFT JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
LEFT JOIN lab_c8_dw.dim_fecha d USING(fecha)
WHERE c.cliente_sk IS NULL OR d.fecha IS NULL;
-- Conciliar agregados por región y estado con C8.1.
WITH origen AS (
 SELECT region,estado,count(*) AS n,sum(total) AS importe
 FROM lab_c8_integrador.pedidos_hist GROUP BY 1,2
), dw AS (
 SELECT c.region,f.estado,count(*) AS n,sum(f.total) AS importe
 FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk) GROUP BY 1,2
)
SELECT coalesce(o.region,d.region) AS region,coalesce(o.estado,d.estado) AS estado,
 o.n AS origen,d.n AS dw,o.importe AS importe_origen,d.importe AS importe_dw
FROM origen o FULL JOIN dw d USING(region,estado)
WHERE o.n IS DISTINCT FROM d.n OR o.importe IS DISTINCT FROM d.importe;
-- Ni vendedores ni BI global pueden consultar hechos directamente.
SELECT has_table_privilege('c7_ventas_norte','lab_c8_dw.fact_pedido','SELECT') AS ventas,
 has_table_privilege('c8_bi_global','lab_c8_dw.fact_pedido','SELECT') AS bi;
```

Esperar cero huérfanos, cero diferencias y ambos permisos `false`. Los conteos esperados originales son 10.000 clientes, 200.000 pedidos y 180.000 confirmados. Si el origen cambió, usar la foto conciliada. Probar la PK y FK con un INSERT inválido dentro de una transacción separada y ROLLBACK; no alterar datos persistentes.

## Tarea 5. Consultar el modelo estrella y comparar metas

```sql
-- Agregar primero al mismo grano de las metas: región/mes.
WITH mensual AS (
 SELECT c.region,date_trunc('month',f.fecha)::date AS mes,
 count(*) AS pedidos,sum(f.total) AS importe
 FROM lab_c8_dw.fact_pedido f JOIN lab_c8_dw.dim_cliente c USING(cliente_sk)
 WHERE f.estado='CONFIRMADO' GROUP BY 1,2
)
SELECT v.region,v.mes,v.pedidos,v.importe,m.meta,
 round(100*v.importe/NULLIF(m.meta,0),2) AS cumplimiento_pct
FROM mensual v LEFT JOIN lab_c8_dw.meta_region m USING(region,mes)
ORDER BY v.mes,v.region;
```

La meta es sintética (110% de ventas iniciales); con importes positivos, el cumplimiento inicial ronda 90,91%, no es un resultado comercial real. Meta cero o ausente devuelve NULL; no inventar 0% ni 100%. Si se unieran metas directamente a cada pedido, el importe de meta se multiplicaría por la cantidad de pedidos. Explicar este error de granularidad.

## Resultado esperado y evidencias

- Modelo estrella, claves sustitutas, calendario continuo, tabla de hechos y metas separadas.
- ETL transaccional con staging, validaciones, upsert y registro de lote.
- Conciliación exacta de filas, importes y estados; cero huérfanos y duplicados de pedido.
- Reejecución sin duplicar hechos, con nueva evidencia de carga.
- Reporte regional mensual con metas capturadas vía FDW y acceso restringido.

**Reto:** diseñar SCD tipo 2 para preservar región histórica (vigencia desde/hasta, clave sustituta por versión y resolución de la versión a la fecha del pedido). Explicar qué cambiaría en la conciliación; no alterar el modelo base.

**Diagnóstico:** `23503` indica FK inválida; `23505` duplicado; fallo de FDW: resolver 8.2 antes de publicar; diferencias: revisar grano, filtros, tipos, bajas y versión de fuente. No borrar hechos ni desactivar FK para forzar resultados. Conservar `lab_c8_dw` para 8.5.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Constraints*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/ddl-constraints.html

PostgreSQL Global Development Group. (s. f.-b). *INSERT*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/sql-insert.html

PostgreSQL Global Development Group. (s. f.-c). *Date/time functions and operators*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/functions-datetime.html

PostgreSQL Global Development Group. (s. f.-d). *Set returning functions*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/functions-srf.html

PostgreSQL Global Development Group. (s. f.-e). *Transaction isolation*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/transaction-iso.html

PostgreSQL Global Development Group. (s. f.-f). *postgres_fdw*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/postgres-fdw.html

Kimball, R., & Ross, M. (2013). *The data warehouse toolkit: The definitive guide to dimensional modeling* (3rd ed.). Wiley.

[⬅️ Anterior](../Practica8-3/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica8-5/README.md)
