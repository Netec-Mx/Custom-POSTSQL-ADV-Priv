# Práctica 8.2. Integración de Datos mediante postgres_fdw

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica8-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica8-3/README.md)

## Objetivo

Integrar un catálogo y metas regionales mediante postgres_fdw, verificar autenticación TLS, permisos remotos y delegación de filtros, sin crear otra base de datos.

Duración sugerida: 75–90 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Pedidos C8.1] --> B[Fuente regional simulada]
 B --> C[Servidor FDW y mapeo]
 C --> D[Tablas foráneas]
 D --> E[Pushdown y permisos]
 E --> F[Metas para DW]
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

Comercial Andina recibe un catálogo de referencia y metas mensuales de una unidad regional. Para mantener `lab_storage` como única base, se simula la fuente externa en `lab_c8_origen`, dentro del mismo clúster, usando una conexión TCP loopback independiente. El servidor FDW se llama `c8_origen`; el esquema consumidor es `lab_c8_fdw`. En la presentación se propone una base remota `lab_fdw_origen`; aquí se sustituye por el esquema de origen para respetar la continuidad del curso. En producción la fuente puede residir en otro servidor o base, con su propia CA, HBA, permisos y disponibilidad.

| Concepto | Función |
|---|---|
| Wrapper | Implementación del acceso externo; `postgres_fdw` conecta PostgreSQL con PostgreSQL. |
| Foreign server | Define host, puerto, base y opciones de conexión. |
| User mapping | Relaciona la identidad local con una identidad remota; puede contener secretos. |
| Foreign table | Definición local de columnas; los datos residen en el origen. |
| Pushdown | Delega filtros, proyecciones y ciertas operaciones al origen. |
| Foreign Scan | Operador del plan que recupera datos externos. |
| fetch_size | Filas recuperadas por lote; ajustar solo después de medir. |

FDW no es una réplica ni una copia de seguridad. La consulta depende de la conexión remota y sus permisos. `postgres_fdw` no ofrece commit remoto en dos fases; no diseñar operaciones distribuidas suponiendo atomicidad global. El catálogo de productos es ilustrativo: los pedidos de C7 no tienen id_producto y no se inventará una relación entre ambos. Las metas sí se relacionan por región y mes.

## Tarea 1. Preparar origen y roles de mínimo privilegio

```sql
-- Confirmar que 8.1 terminó y TLS de 7.1 sigue activo.
SELECT to_regclass('lab_c8_integrador.pedidos_hist');
SHOW ssl;
SHOW password_encryption;
SELECT name,default_version,installed_version FROM pg_available_extensions
WHERE name='postgres_fdw';
BEGIN;
CREATE SCHEMA lab_c8_origen;
CREATE SCHEMA lab_c8_fdw;
REVOKE ALL ON SCHEMA lab_c8_origen,lab_c8_fdw FROM PUBLIC;
-- Catálogo pequeño, datos sintéticos independientes de los pedidos.
CREATE TABLE lab_c8_origen.productos (
 id_producto integer PRIMARY KEY,nombre text NOT NULL,categoria text NOT NULL
);
INSERT INTO lab_c8_origen.productos VALUES
 (1,'Portátil','TECNOLOGIA'),(2,'Monitor','TECNOLOGIA'),
 (3,'Silla','OFICINA'),(4,'Escritorio','OFICINA');
-- Meta didáctica: 110% del importe confirmado de la foto inicial.
-- No es una meta aprobada por la empresa ni una previsión real.
CREATE TABLE lab_c8_origen.metas_region (
 region text NOT NULL,mes date NOT NULL,meta numeric(18,2) NOT NULL CHECK(meta>=0),
 PRIMARY KEY(region,mes)
);
INSERT INTO lab_c8_origen.metas_region
SELECT region,date_trunc('month',fecha)::date,round(sum(total)*1.10,2)
FROM lab_c8_integrador.pedidos_hist WHERE estado='CONFIRMADO' GROUP BY 1,2;
-- Rol remoto LOGIN: solo lectura en el esquema de origen.
CREATE ROLE c8_fdw_lector LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
-- Rol local NOLOGIN: no tiene acceso directo al esquema de origen.
CREATE ROLE c8_fdw_consulta NOLOGIN NOSUPERUSER NOBYPASSRLS;
GRANT CONNECT ON DATABASE lab_storage TO c8_fdw_lector;
GRANT USAGE ON SCHEMA lab_c8_origen TO c8_fdw_lector;
GRANT SELECT ON lab_c8_origen.productos,lab_c8_origen.metas_region TO c8_fdw_lector;
GRANT USAGE ON SCHEMA lab_c8_fdw TO c8_fdw_consulta;
COMMIT;
-- Comprobar que no se concede acceso a pedidos protegidos.
SELECT has_table_privilege('c8_fdw_lector','lab_c7_integrador.pedidos','SELECT') AS acceso_c7,
       has_schema_privilege('c8_fdw_consulta','lab_c8_origen','USAGE') AS acceso_origen;
```

Esperar ambos `false`. Si existen privilegios heredados o de PUBLIC no previstos, revisar antes de seguir. La cuenta remota tiene LOGIN, por lo que se restringe también a la conexión de laboratorio. No conceder membresías C7 ni permisos globales.

## Tarea 2. Configurar conexión TLS de loopback

Salir de psql. En Bash como root, comprobar CA y respaldar HBA. La CA de 7.1 tiene SAN para localhost y 127.0.0.1; no regenerarla. Si falta o venció, resolver en 7.1 antes de seguir.

```bash
TLS=/etc/postgresql/18/main/c7-tls
HBA=$(runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -c 'SHOW hba_file;')
openssl verify -CAfile "$TLS/ca.crt" "$TLS/server.crt"
openssl x509 -in "$TLS/server.crt" -checkend 0 -noout
# Comprobar que postgres puede leer la CA.
runuser -u postgres -- test -r "$TLS/ca.crt"
# Si alguna comprobación falla, detenerse antes de editar.
BACKUP=$(mktemp -d /root/c8-fdw-XXXXXX)
chmod 700 "$BACKUP"
cp -p "$HBA" "$BACKUP/pg_hba.conf"
printf 'Respaldo HBA: %s\n' "$BACKUP"
# No repetir si ya existe el bloque C8; revisar primero.
grep -n 'BEGIN C8 FDW LAB' "$HBA" || true
```

Si el bloque no existe, anteponer únicamente reglas para `c8_fdw_lector` y conservar todas las demás, incluidas las de C7:

```bash
TMP=$(mktemp)
{
  printf '%s\n' '# BEGIN C8 FDW LAB' \
    'hostssl lab_storage c8_fdw_lector 127.0.0.1/32 scram-sha-256' \
    'host all c8_fdw_lector 0.0.0.0/0 reject' \
    'host all c8_fdw_lector ::/0 reject' \
    'local all c8_fdw_lector reject' '# END C8 FDW LAB'
  cat "$HBA"
} > "$TMP"
cat "$TMP" > "$HBA"
rm "$TMP"
runuser -u postgres -- psql -X -p 5432 -d lab_storage -c \
 'SELECT line_number,error FROM pg_hba_file_rules WHERE error IS NOT NULL;'
```

Si hay errores, no recargar; restaurar el respaldo recién creado (si no hubo otros cambios) y validar. Si hay cero errores:

```bash
pg_ctlcluster 18 main reload
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

En psql, configurar SCRAM para la sesión y asignar una contraseña aleatoria exclusiva del laboratorio mediante la orden interactiva (no escribirla en Git):

```sql
SET password_encryption='scram-sha-256';
\password c8_fdw_lector
```

Guardar temporalmente la contraseña en un gestor aprobado. Probar desde Bash tras salir de psql:

```bash
# -W solicita la contraseña; verify-full valida CA e identidad.
psql -X -W "host=127.0.0.1 port=5432 dbname=lab_storage user=c8_fdw_lector sslmode=verify-full sslrootcert=$TLS/ca.crt gssencmode=disable" \
 -c 'SELECT current_user, count(*) FROM lab_c8_origen.productos GROUP BY 1;'
# Prueba negativa: debe ser rechazada por HBA sin TLS.
psql -X "host=127.0.0.1 port=5432 dbname=lab_storage user=c8_fdw_lector sslmode=disable gssencmode=disable" -c 'SELECT 1;'
```

Esperar cuatro productos en la prueba positiva y rechazo en la negativa. No desactivar TLS para corregir errores de certificados. Mantener la sesión administrativa por socket.

## Tarea 3. Crear servidor, mapeo y tablas foráneas

Volver a psql como administrador. Crear la extensión en `lab_storage`; si no está disponible, verificar paquetes PG18 autorizados. El servidor utiliza la CA de C7 y no cambia sus certificados.

```sql
CREATE EXTENSION IF NOT EXISTS postgres_fdw;
CREATE SERVER c8_origen FOREIGN DATA WRAPPER postgres_fdw
OPTIONS (host '127.0.0.1',port '5432',dbname 'lab_storage',
 sslmode 'verify-full',sslrootcert '/etc/postgresql/18/main/c7-tls/ca.crt',
 gssencmode 'disable',connect_timeout '5',fetch_size '100');
GRANT USAGE ON FOREIGN SERVER c8_origen TO c8_fdw_consulta;
-- Definiciones locales compatibles con las columnas del origen.
CREATE FOREIGN TABLE lab_c8_fdw.productos (
 id_producto integer,nombre text,categoria text
) SERVER c8_origen OPTIONS(schema_name 'lab_c8_origen',table_name 'productos');
CREATE FOREIGN TABLE lab_c8_fdw.metas_region (
 region text,mes date,meta numeric(18,2)
) SERVER c8_origen OPTIONS(schema_name 'lab_c8_origen',table_name 'metas_region');
GRANT SELECT ON lab_c8_fdw.productos,lab_c8_fdw.metas_region TO c8_fdw_consulta;
```

El mapeo requiere la contraseña real del rol remoto. No utilizar una contraseña fija ni mostrar `umoptions`. El secreto puede quedar almacenado en el catálogo y aparecer en herramientas de registro; limitar acceso a administradores, proteger respaldos y rotar al finalizar el curso. La siguiente provisión es exclusiva del laboratorio, con autorización del instructor: suspende temporalmente el registro de sentencias **solo en esta sesión** para evitar registrar el secreto. Si la política de auditoría no lo permite, solicitar un mecanismo de aprovisionamiento seguro al DBA y no ejecutar el bloque. No modificar `ALTER DATABASE` ni la configuración global de C7. Salir de psql y ejecutar en Bash como root:

```bash
# Introducir la misma contraseña de Tarea 2 sin eco ni historial.
read -rs -p 'Contraseña del rol remoto C8: ' C8_FDW_PASSWORD; echo
# Se pasa solo al proceso de aprovisionamiento; no queda en un archivo.
runuser -u postgres -- env C8_FDW_PASSWORD="$C8_FDW_PASSWORD" \
 psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1 <<'SQL'
\getenv fdw_password C8_FDW_PASSWORD
-- Configuración temporal de la sesión privilegiada, no global.
SET log_statement='none';
SET log_duration=off;
SET log_min_duration_statement=-1;
SET log_min_duration_sample=-1;
SET log_transaction_sample_rate=0;
SET log_min_error_statement='panic';
SET pgaudit.log='none';
-- Si pg_stat_statements ya estaba precargado, desactivar captura de utilidades
-- solo en esta sesión. El bloque DO comprueba si el parámetro existe.
DO $$ BEGIN
 IF current_setting('pg_stat_statements.track_utility',true) IS NOT NULL THEN
  PERFORM set_config('pg_stat_statements.track_utility','off',false);
 END IF;
END $$;
CREATE USER MAPPING FOR c8_fdw_consulta SERVER c8_origen
OPTIONS(user 'c8_fdw_lector',password :'fdw_password');
\unset fdw_password
SQL
unset C8_FDW_PASSWORD
```

La sesión termina y recupera la configuración habitual de auditoría en conexiones nuevas. No se garantiza que otros sistemas externos, procesos privilegiados o errores no capturen el secreto: usar credencial desechable, evitar `set -x`, no grabar la terminal y revisar el procedimiento institucional. Registrar únicamente el evento de aprovisionamiento sin secreto. Si falla, no imprimir la contraseña ni repetir sin revisar el mapeo existente. Para rotar posteriormente usar `ALTER USER MAPPING ... OPTIONS (SET password ...)` por el mismo canal autorizado.

## Tarea 4. Verificar consultas, pushdown y permisos

```sql
-- Desde una sesión administrativa nueva; no consultar umoptions.
SELECT srvname,fdwname FROM pg_foreign_server s
JOIN pg_foreign_data_wrapper w ON w.oid=s.srvfdw WHERE srvname='c8_origen';
SELECT foreign_table_schema,foreign_table_name,foreign_server_name
FROM information_schema.foreign_tables WHERE foreign_table_schema='lab_c8_fdw';
SET ROLE c8_fdw_consulta;
EXPLAIN (VERBOSE,COSTS OFF)
SELECT id_producto,nombre FROM lab_c8_fdw.productos WHERE categoria='TECNOLOGIA';
SELECT id_producto,nombre FROM lab_c8_fdw.productos WHERE categoria='TECNOLOGIA' ORDER BY 1;
SELECT region,count(*) AS meses,sum(meta) AS meta_total
FROM lab_c8_fdw.metas_region GROUP BY region ORDER BY region;
RESET ROLE;
-- La conexión remota puede permanecer abierta en la sesión local.
SELECT a.usename,a.client_addr,s.ssl,s.version,s.cipher
FROM pg_stat_activity a JOIN pg_stat_ssl s USING(pid)
WHERE a.usename='c8_fdw_lector';
```

Buscar `Foreign Scan` y `Remote SQL` con filtro de categoría; se esperan dos productos. Algunas agregaciones pueden delegarse, no todas. Si no se observa conexión TLS, repetir la consulta FDW en la misma sesión y verificar antes de cerrarla.

Pruebas negativas: ejecutar cada bloque por separado en psql interactivo o DBeaver; se espera `42501` y luego `ROLLBACK` (con ON_ERROR_STOP en un archivo, el proceso termina y revierte la transacción).

```sql
BEGIN;
SET LOCAL ROLE c8_fdw_consulta;
SELECT * FROM lab_c8_origen.productos; -- denegado: esquema de origen privado
ROLLBACK;
```

```sql
BEGIN;
SET LOCAL ROLE c8_fdw_consulta;
INSERT INTO lab_c8_fdw.productos VALUES(99,'Prueba','OFICINA'); -- denegado
ROLLBACK;
```

El rol remoto tampoco tiene INSERT, UPDATE o DELETE. No conceder esos privilegios para que una prueba negativa funcione. No confundir las ACL de la tabla foránea con las del origen.

## Tarea 5. Conciliar metas e inspeccionar el plan

```sql
-- Guardar una captura temporal bajo la identidad local autorizada.
BEGIN;
SET LOCAL ROLE c8_fdw_consulta;
CREATE TEMP TABLE c8_metas_comparar AS SELECT * FROM lab_c8_fdw.metas_region;
RESET ROLE;
-- El administrador puede consultar la temporal y el origen en esta sesión.
(SELECT * FROM c8_metas_comparar EXCEPT ALL SELECT * FROM lab_c8_origen.metas_region)
UNION ALL
(SELECT * FROM lab_c8_origen.metas_region EXCEPT ALL SELECT * FROM c8_metas_comparar);
ROLLBACK;
```

Esperar cero diferencias con la fuente estable. En 8.4 se hará una captura persistente de metas, evitando que los tableros dependan de la disponibilidad FDW. Para una fuente real, medir latencia, volumen transferido, índices remotos y disponibilidad. No comparar tiempos de loopback con una red de producción.

## Resultado esperado y evidencias

- Origen y consumidor en `lab_storage`, roles dedicados, HBA específica y TLS verificado.
- Catálogo de cuatro productos, metas por región/mes y tablas foráneas consultables.
- Plan `Foreign Scan`, `Remote SQL` y prueba de filtro delegado; conciliación sin diferencias.
- Pruebas negativas de acceso directo y escritura; C7 permanece intacto.
- Registro de configuración sin contraseñas ni opciones secretas.

**Reto:** diseñar la variante con un servidor PostgreSQL externo y explicar cambios en host, CA, HBA, permisos, disponibilidad y costes. No conectar a servidores no autorizados.

**Diagnóstico:** `password is required` o autenticación fallida: revisar mapeo, rol y SCRAM; `no pg_hba.conf entry`: revisar orden y TLS; error de certificado: revisar CA/SAN/vencimiento; `permission denied`: comprobar ACL locales y remotas; error de tipo: comparar definiciones. No conceder superusuario ni desactivar TLS como solución. Conservar objetos FDW para 8.4.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *postgres_fdw*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/postgres-fdw.html

PostgreSQL Global Development Group. (s. f.-b). *Foreign data*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/ddl-foreign-data.html

PostgreSQL Global Development Group. (s. f.-c). *CREATE USER MAPPING*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/sql-createusermapping.html

PostgreSQL Global Development Group. (s. f.-d). *CREATE FOREIGN TABLE*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/sql-createforeigntable.html

PostgreSQL Global Development Group. (s. f.-e). *The pg_hba.conf file*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/auth-pg-hba-conf.html

PostgreSQL Global Development Group. (s. f.-f). *SSL support*. PostgreSQL 18 documentation. https://www.postgresql.org/docs/18/libpq-ssl.html

[⬅️ Anterior](../Practica8-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica8-3/README.md)
