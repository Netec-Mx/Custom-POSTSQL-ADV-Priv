# Práctica 8.1. Implementación de Particionamiento Declarativo

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../../Capitulo07/Practica7-6/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica8-2/README.md)

## Objetivo

Implementar particionamiento declarativo por fecha, reutilizando los pedidos y clientes protegidos de C7; comprobar enrutamiento, integridad, poda y mantenimiento sin alterar el origen.

Duración sugerida: 75–90 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[7.6 Controles y evidencias] --> B[Inventario C7]
 B --> C[Tabla padre RANGE]
 C --> D[Particiones y carga]
 D --> E[Pruning y conciliación]
 E --> F[8.2 Integración FDW]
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

Comercial Andina necesita consultar históricos y retirar períodos antiguos sin afectar los controles de seguridad establecidos. La fuente autorizada es `lab_c7_integrador.pedidos` (id_pedido, id_cliente, region, total, estado, fecha) y `lab_c7_integrador.clientes` (id_cliente, nombre, region). Se conserva el grano de un pedido y se omite el nombre del cliente en la copia C8. En la carga original: 10.000 clientes, 200.000 pedidos, 180.000 confirmados. Los conteos observados prevalecen si la carga cambió.

| Concepto | Aplicación y limitación |
|---|---|
| Tabla padre | Relación lógica sin almacenamiento propio; las hojas almacenan las filas. |
| RANGE | Intervalos con límite inferior inclusivo y superior exclusivo; útil para fechas. |
| LIST | Valores discretos, por ejemplo regiones; requiere gestionar valores nuevos. |
| HASH | Distribución por módulo y residuo; no equivale a distribuir entre servidores. |
| DEFAULT | Recibe filas sin partición explícita; vigilar crecimiento y validar antes de adjuntar nuevas hojas. |
| Partition pruning | Elimina hojas incompatibles con el predicado; no depende de un índice. |
| PK/UNIQUE | En una tabla particionada debe incluir todas las columnas de la clave de partición; no hay índice único global independiente. |
| Retención | DETACH PARTITION separa una hoja; DROP elimina sus datos. Requiere autorización y respaldo. |

Analogía: un archivo de facturas organizado por mes permite abrir solo los archivadores necesarios. Si se busca por cliente sin fecha, quizá sea necesario revisar todos.

## Tarea 1. Recuperar la línea base y controles de 7.6

```sql
-- Verificar los objetos reales; si falta alguno, completar 7.2 y 7.6.
SELECT to_regclass('lab_c7_integrador.clientes') AS clientes,
       to_regclass('lab_c7_integrador.pedidos') AS pedidos,
       to_regclass('lab_c7_integrador.controles') AS controles;
-- Revisar evidencias sin declarar controles automáticamente verificados.
SELECT codigo, estado, responsable FROM lab_c7_integrador.controles ORDER BY codigo;
SELECT tablename, policyname, roles FROM pg_policies
WHERE schemaname='lab_c7_integrador' ORDER BY 1,2;
-- Comprobar fechas reales y métricas de la fuente autorizada.
SELECT min(fecha), max(fecha), count(*) AS pedidos,
       count(*) FILTER (WHERE estado='CONFIRMADO') AS confirmados,
       sum(total) AS importe FROM lab_c7_integrador.pedidos;
SELECT count(*) AS clientes FROM lab_c7_integrador.clientes;
-- Comprobar que el reporte protegido conserva los totales de C6.
WITH c6 AS (
 SELECT c.region,count(*) AS n,sum(p.total) AS importe
 FROM lab_c6_integrador.pedidos p JOIN lab_c6_integrador.clientes c USING(id_cliente)
 WHERE p.estado='CONFIRMADO' GROUP BY 1
), c7 AS (
 SELECT region,count(*) AS n,sum(total) AS importe
 FROM lab_c7_integrador.pedidos WHERE estado='CONFIRMADO' GROUP BY 1
)
SELECT coalesce(c6.region,c7.region) AS region,
       c6.n AS n_c6,c7.n AS n_c7,c6.importe AS importe_c6,c7.importe AS importe_c7
FROM c6 FULL JOIN c7 USING(region)
WHERE c6.n IS DISTINCT FROM c7.n OR c6.importe IS DISTINCT FROM c7.importe;
```

Esperar cero diferencias si las fuentes no cambiaron. Si existen diferencias, investigar y documentar cuál es la versión autorizada; no actualizar C7 ni regenerar C6 para forzar coincidencias. No continuar con una fuente vacía. Mantener los controles C7 sin cambios.

## Tarea 2. Crear el modelo particionado y sus hojas mensuales

```sql
BEGIN ISOLATION LEVEL REPEATABLE READ;
CREATE SCHEMA lab_c8_integrador;
REVOKE ALL ON SCHEMA lab_c8_integrador FROM PUBLIC;
-- Copia mínima de clientes: no se necesita nombre para análisis regional.
CREATE TABLE lab_c8_integrador.clientes (
 id_cliente integer PRIMARY KEY,
 region text NOT NULL,
 UNIQUE(id_cliente,region)
);
INSERT INTO lab_c8_integrador.clientes
SELECT id_cliente,region FROM lab_c7_integrador.clientes;
-- Padre: conserva todos los atributos necesarios para C8.
CREATE TABLE lab_c8_integrador.pedidos_hist (
 id_pedido bigint NOT NULL,
 id_cliente integer NOT NULL,
 region text NOT NULL,
 fecha date NOT NULL,
 total numeric(12,2) NOT NULL CHECK(total>=0),
 estado text NOT NULL,
 PRIMARY KEY(id_pedido,fecha),
 FOREIGN KEY(id_cliente,region)
  REFERENCES lab_c8_integrador.clientes(id_cliente,region)
) PARTITION BY RANGE(fecha);
-- Crear una hoja por mes REAL de la fuente, sin fechas codificadas.
DO $$
DECLARE inicio date; fin date; m date;
BEGIN
 SELECT date_trunc('month',min(fecha))::date,
        date_trunc('month',max(fecha))::date
 INTO inicio,fin FROM lab_c7_integrador.pedidos;
 IF inicio IS NULL THEN RAISE EXCEPTION 'Fuente vacía'; END IF;
 IF fin > inicio + interval '120 months' THEN
   RAISE EXCEPTION 'Rango superior a 10 años: revisar granularidad';
 END IF;
 m := inicio;
 WHILE m <= fin LOOP
   -- %I protege el nombre de tabla; %L representa límites literales.
   EXECUTE format('CREATE TABLE lab_c8_integrador.%I PARTITION OF lab_c8_integrador.pedidos_hist FOR VALUES FROM (%L) TO (%L)',
     'pedidos_'||to_char(m,'YYYY_MM'),m,(m+interval '1 month')::date);
   m := (m+interval '1 month')::date;
 END LOOP;
END $$;
CREATE TABLE lab_c8_integrador.pedidos_default
 PARTITION OF lab_c8_integrador.pedidos_hist DEFAULT;
-- Índice particionado: PostgreSQL crea índices correspondientes en las hojas.
CREATE INDEX c8_hist_fecha_idx ON lab_c8_integrador.pedidos_hist(fecha);
-- Insertar en el padre: el motor decide la hoja.
INSERT INTO lab_c8_integrador.pedidos_hist(id_pedido,id_cliente,region,fecha,total,estado)
SELECT id_pedido,id_cliente,region,fecha,total,estado FROM lab_c7_integrador.pedidos;
-- Conciliación exacta dentro de la misma instantánea; abortar si hay diferencias.
DO $$
BEGIN
 IF EXISTS (
  (SELECT id_pedido,id_cliente,region,fecha,total,estado FROM lab_c7_integrador.pedidos
   EXCEPT ALL SELECT id_pedido,id_cliente,region,fecha,total,estado FROM lab_c8_integrador.pedidos_hist)
  UNION ALL
  (SELECT id_pedido,id_cliente,region,fecha,total,estado FROM lab_c8_integrador.pedidos_hist
   EXCEPT ALL SELECT id_pedido,id_cliente,region,fecha,total,estado FROM lab_c7_integrador.pedidos)
 ) THEN RAISE EXCEPTION 'Carga no conciliada'; END IF;
END $$;
COMMIT;
ANALYZE lab_c8_integrador.pedidos_hist;
```

El índice de fecha se evalúa posteriormente; no garantiza mejoras. La PK compuesta permite el mismo id en fechas diferentes: la unicidad de negocio se verifica explícitamente en esta carga y se impondrá por id en la tabla de hechos C8.4. No usar la copia como sistema transaccional.

## Tarea 3. Inspeccionar distribución y límites

```sql
SELECT relid,parentrelid,isleaf,level,
       pg_size_pretty(pg_total_relation_size(relid)) AS tamano
FROM pg_partition_tree('lab_c8_integrador.pedidos_hist');
SELECT tableoid::regclass AS hoja,count(*) AS filas,min(fecha),max(fecha)
FROM lab_c8_integrador.pedidos_hist GROUP BY 1 ORDER BY 1;
SELECT count(*) AS fuera_de_rango FROM lab_c8_integrador.pedidos_default;
SELECT id_pedido,count(*) FROM lab_c8_integrador.pedidos_hist
GROUP BY id_pedido HAVING count(*)>1;
SELECT c.relname,pg_get_expr(c.relpartbound,c.oid) AS limite
FROM pg_class c JOIN pg_inherits i ON i.inhrelid=c.oid
WHERE i.inhparent='lab_c8_integrador.pedidos_hist'::regclass ORDER BY 1;
```

Esperar DEFAULT vacía y cero duplicados por id. Registrar tamaños reales, no cifras inventadas. Si DEFAULT contiene datos, investigar la fecha y las particiones antes de moverlos.

## Tarea 4. Comparar poda activada y desactivada

En psql, capturar el primer mes con datos. En DBeaver ejecutar la primera consulta sin `\gset`, sustituir `:'desde'` y `:'hasta'` por los literales DATE observados en ambos planes.

```sql
SELECT date_trunc('month',min(fecha))::date AS desde,
       (date_trunc('month',min(fecha))+interval '1 month')::date AS hasta
FROM lab_c8_integrador.pedidos_hist
\gset
BEGIN;
SET LOCAL enable_partition_pruning=on;
EXPLAIN (ANALYZE,BUFFERS)
SELECT count(*),sum(total) FROM lab_c8_integrador.pedidos_hist
WHERE fecha>=:'desde'::date AND fecha<:'hasta'::date;
SET LOCAL enable_partition_pruning=off;
EXPLAIN (ANALYZE,BUFFERS)
SELECT count(*),sum(total) FROM lab_c8_integrador.pedidos_hist
WHERE fecha>=:'desde'::date AND fecha<:'hasta'::date;
ROLLBACK;
```

Comparar hojas, Planning Time, Execution Time, buffers y filas; repetir alternando orden para reducir efecto de caché. Con poda activa, solo la hoja del mes debería participar. Sin poda pueden aparecer más hojas, aunque otros mecanismos del plan pueden reducir trabajo. El resultado debe ser idéntico. No cambiar parámetros globales ni deshabilitar escaneos en producción.

## Tarea 5. Probar enrutamiento y retención sin conservar cambios

```sql
BEGIN;
-- Identificador negativo de prueba; fecha fuera del último mes existente.
INSERT INTO lab_c8_integrador.pedidos_hist
SELECT -8001,id_cliente,region,
       (date_trunc('month',(SELECT max(fecha) FROM lab_c8_integrador.pedidos_hist))
        +interval '1 month')::date,0,'PENDIENTE'
FROM lab_c8_integrador.clientes ORDER BY id_cliente LIMIT 1;
SELECT id_pedido,fecha,tableoid::regclass AS hoja
FROM lab_c8_integrador.pedidos_hist WHERE id_pedido=-8001;
ROLLBACK;
-- Confirmar que no quedó el dato de prueba.
SELECT count(*) FROM lab_c8_integrador.pedidos_hist WHERE id_pedido=-8001;
```

Esperar DEFAULT en la transacción y cero después. Para practicar LIST y HASH, utilizar tablas temporales no relacionadas con datos reales:

```sql
BEGIN;
CREATE TEMP TABLE c8_lista(region text) PARTITION BY LIST(region);
CREATE TEMP TABLE c8_lista_n PARTITION OF c8_lista FOR VALUES IN ('Norte');
CREATE TEMP TABLE c8_lista_otra PARTITION OF c8_lista DEFAULT;
INSERT INTO c8_lista VALUES ('Norte'),('Sur');
SELECT region,tableoid::regclass FROM c8_lista;
CREATE TEMP TABLE c8_hash(id integer) PARTITION BY HASH(id);
CREATE TEMP TABLE c8_hash_0 PARTITION OF c8_hash FOR VALUES WITH(MODULUS 2,REMAINDER 0);
CREATE TEMP TABLE c8_hash_1 PARTITION OF c8_hash FOR VALUES WITH(MODULUS 2,REMAINDER 1);
INSERT INTO c8_hash SELECT generate_series(1,20);
SELECT tableoid::regclass,count(*) FROM c8_hash GROUP BY 1;
ROLLBACK;
```

Para retención real: revisar dependencias, respaldar, verificar DEFAULT, planificar bloqueo y usar DETACH PARTITION solo con autorización. No separar ni borrar las hojas que alimentarán 8.4. La distribución HASH no garantiza exactamente la misma cantidad por hoja.

## Resultado esperado y evidencias

- Línea base C7, matriz de controles consultada y comparación regional C6/C7.
- Padre `pedidos_hist`, hojas mensuales, DEFAULT e índices; 200.000 pedidos y 10.000 clientes si se conserva la carga original.
- Cero diferencias de filas, cero duplicados de id y DEFAULT vacía después de la carga.
- Planes comparables con poda activada y desactivada, sin prometer una reducción fija.
- Pruebas RANGE, LIST y HASH revertidas; datos originales y RLS C7 intactos.

**Reto:** proponer granularidad trimestral frente a mensual para cinco años de datos y justificarla según filtros, retención, cantidad de hojas y tiempo de planificación.

**Diagnóstico:** `no partition ... found` indica ausencia de hoja aplicable (si no hay DEFAULT); un error de solapamiento indica límites incompatibles; una PK que no incluye fecha es inválida en este diseño. Si el plan no poda, revisar filtros, tipos y `enable_partition_pruning`. No eliminar objetos para solucionar errores. Conservar `lab_c8_integrador` para 8.2–8.5.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Table partitioning*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/ddl-partitioning.html

PostgreSQL Global Development Group. (s. f.-b). *CREATE TABLE*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/sql-createtable.html

PostgreSQL Global Development Group. (s. f.-c). *ALTER TABLE*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/sql-altertable.html

PostgreSQL Global Development Group. (s. f.-d). *Using EXPLAIN*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/using-explain.html

PostgreSQL Global Development Group. (s. f.-e). *Row security policies*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/ddl-rowsecurity.html

[⬅️ Anterior](../../Capitulo07/Practica7-6/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica8-2/README.md)
