# Práctica 7.3. Auditoría de Actividades mediante pgaudit

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica7-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-4/README.md)

## Objetivo

Instalar y activar pgAudit para generar evidencias de lectura, escritura, DDL y administración de roles, distinguiendo auditoría de sesión y de objetos.

Duración sugerida: 50–65 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Roles y RLS 7.2] --> B[Instalar pgAudit]
 B --> C[Precarga y reinicio]
 C --> D[Auditoría de sesión y objetos]
 D --> E[Análisis de logs]
```

## Preparación común

Trabajar en el contenedor existente, con PostgreSQL 18 y Debian 13. No modificar Compose, Dockerfile ni entrypoint. No ejecutar en réplicas ni en clústeres de HA. Las pruebas de seguridad se realizan exclusivamente en el laboratorio.

**PowerShell (equipo anfitrión):**

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

**Bash (dentro del contenedor):**

```bash
# Identificar el clúster principal y su puerto; debe estar online.
pg_lsclusters
# Entrar por el socket local como administrador del laboratorio.
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

**SQL (psql o DBeaver):**

```sql
-- Confirmar que se trabaja en el servidor correcto y no en una réplica.
SELECT current_database() AS base,
       current_setting('server_version') AS version,
       pg_is_in_recovery() AS replica;
```

Esperar `lab_storage`, versión 18.x y `false`. DBeaver utiliza la conexión existente a `localhost:55432` si sigue publicado; después de configurar TLS puede requerir actualizar la confianza del certificado. Ejecutar SQL en autocommit salvo transacciones explícitas. Los comandos Bash y las órdenes de psql (`\q`, `\password`, `\gexec`) no se ejecutan en el editor SQL de DBeaver. Mantener una sesión administrativa local para recuperación. Ejecutar las tareas de creación una sola vez; si ya existen objetos `c7_*`, revisar sus definiciones antes de continuar, sin borrarlos ni recrearlos a ciegas.

## Caso empresarial y fundamentos

Comercial Andina ya controla el acceso regional. Ahora necesita registrar las operaciones relevantes para investigar incidentes y demostrar la ejecución de controles. pgAudit es una extensión externa compatible con PostgreSQL, no una característica incluida en el núcleo.

| Categoría | Ejemplos |
|---|---|
| READ | SELECT y COPY desde una relación o consulta. |
| WRITE | INSERT, UPDATE, DELETE, TRUNCATE y COPY hacia una relación. |
| DDL | Cambios de objetos, excepto los clasificados en ROLE. |
| ROLE | GRANT, REVOKE y administración de roles. |
| FUNCTION | Llamadas a funciones y bloques DO según la clasificación de pgAudit. |
| Auditoría de objetos | Selección de relaciones y operaciones SELECT, INSERT, UPDATE, DELETE mediante un rol auditor. |

La auditoría no impide una operación ni vuelve inmutables los logs. Un evento registrado tampoco demuestra por sí solo que la transacción se confirmó. Los triggers del capítulo 5 aportan información funcional distinta.

## Tarea 1. Comprobar dependencias e instalar la extensión

```sql
-- Comprobar que las políticas de 7.2 están presentes.
SELECT tablename,policyname FROM pg_policies
WHERE schemaname='lab_c7_integrador' ORDER BY tablename,policyname;
SHOW shared_preload_libraries;
SELECT name,default_version,installed_version FROM pg_available_extensions
WHERE name='pgaudit';
```

Salir de psql (`\q`). Como root dentro del contenedor:

```bash
# Consultar disponibilidad para PostgreSQL 18 en los repositorios configurados.
apt-cache policy postgresql-18-pgaudit
# Si no hay candidato, actualizar índices y volver a consultar.
apt-get update
apt-cache policy postgresql-18-pgaudit
# Ejecutar solo si existe candidato compatible; revisar la transacción de paquetes.
apt-get install postgresql-18-pgaudit
# Confirmar instalación.
dpkg-query -W postgresql-18-pgaudit
```

Si no hay candidato, detener esta práctica y solicitar al instructor un repositorio/paquete compatible con PG18. No instalar la versión de otra rama mayor ni modificar Dockerfile o Compose. Si ya está instalado, omitir la instalación. El cambio en un contenedor existente puede perderse al recrearlo.

## Tarea 2. Precarga segura y reinicio del clúster

```bash
# Respaldo de configuración automática si existe. Anotar la ruta.
BACKUP=$(mktemp -d /root/c7-pgaudit-XXXXXX)
chmod 700 "$BACKUP"
DATA=$(runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -c 'SHOW data_directory;')
if [ -f "$DATA/postgresql.auto.conf" ]; then
  cp -p "$DATA/postgresql.auto.conf" "$BACKUP/"
fi
printf 'Respaldo: %s\n' "$BACKUP"
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

En psql, ejecutar fuera de una transacción:

```sql
-- Guardar el valor previo en las evidencias.
SHOW shared_preload_libraries;
-- Generar ALTER SYSTEM conservando la lista actual; no duplicar pgaudit.
SELECT format('ALTER SYSTEM SET shared_preload_libraries = %L',
       concat_ws(', ',NULLIF(current_setting('shared_preload_libraries'),''),'pgaudit'))
WHERE NOT ('pgaudit' = ANY(regexp_split_to_array(
       replace(current_setting('shared_preload_libraries'),'"',''),'\s*,\s*')))
\gexec
```

`\gexec` es una orden de psql: ejecuta el SQL generado. No colocar punto y coma antes de `\gexec`. Si se usa DBeaver, ejecutar la consulta con punto y coma, copiar el `ALTER SYSTEM` devuelto y ejecutarlo por separado con autocommit. Si no devuelve filas, pgaudit ya está en la lista. Revisar listas no convencionales (rutas de biblioteca, nombres entrecomillados) antes de aplicar el cambio.

```sql
SELECT sourcefile,sourceline,name,setting,error FROM pg_file_settings
WHERE name='shared_preload_libraries' OR error IS NOT NULL;
```

Salir con `\q`. Reiniciar solo el clúster principal en una ventana autorizada; esto interrumpe sesiones activas.

```bash
pg_ctlcluster 18 main restart
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

```sql
-- La precarga debe incluir pgaudit antes de crear la extensión.
SHOW shared_preload_libraries;
CREATE EXTENSION IF NOT EXISTS pgaudit;
SELECT extname,extversion FROM pg_extension WHERE extname='pgaudit';
-- Auditoría base para futuras conexiones a lab_storage; no activar READ globalmente.
ALTER DATABASE lab_storage SET pgaudit.log = 'ddl,role,write';
ALTER DATABASE lab_storage SET pgaudit.log_parameter = off;
-- Activar categorías ampliadas solo en la sesión de prueba actual.
SET pgaudit.log = 'read,write,ddl,role';
SET pgaudit.log_parameter = off;
SHOW pgaudit.log;
SHOW pgaudit.log_parameter;
SHOW log_destination;
SHOW logging_collector;
SHOW log_line_prefix;
SELECT pg_current_logfile();
```

Crear la extensión antes de configurar `pgaudit.log` permite obtener detalles de objetos DDL. `pgaudit.log_parameter=off` evita el registro separado de parámetros, pero las sentencias con literales pueden contener datos sensibles: no ejecutar contraseñas ni secretos en estas pruebas. Los ajustes de `ALTER DATABASE` se aplican a nuevas sesiones; `SET` aplica a la actual.

## Tarea 3. Auditoría de sesión con datos de 7.2

```sql
-- Identificador de sesión para correlacionar con el log (si el prefijo lo incluye).
SELECT pg_backend_pid(),current_user,session_user,clock_timestamp();
SET application_name='c7_auditoria_sesion';
BEGIN;
-- DDL de prueba, en un objeto aislado y reversible.
CREATE TABLE lab_c7_integrador.auditoria_demo (id integer PRIMARY KEY, nota text);
INSERT INTO lab_c7_integrador.auditoria_demo VALUES (1,'prueba sintetica');
GRANT SELECT ON lab_c7_integrador.auditoria_demo TO c7_ventas_norte;
SET LOCAL ROLE c7_ventas_norte;
-- READ sobre datos protegidos por RLS.
SELECT count(*) FROM lab_c7_integrador.pedidos WHERE region='Norte';
-- WRITE de prueba, solo sobre un pedido de Norte.
UPDATE lab_c7_integrador.pedidos SET total=total+1 WHERE id_pedido=1;
SELECT * FROM lab_c7_integrador.auditoria_demo;
RESET ROLE;
REVOKE SELECT ON lab_c7_integrador.auditoria_demo FROM c7_ventas_norte;
ROLLBACK;
-- No quedan cambios en pedidos ni la tabla temporal de prueba.
SELECT to_regclass('lab_c7_integrador.auditoria_demo') AS debe_ser_null;
```

El registro de auditoría puede conservar eventos de una transacción revertida. Correlacionar con la evidencia de ROLLBACK; no interpretar el log como confirmación de persistencia. Con `SET ROLE`, el prefijo del log puede mostrar la identidad de sesión, no necesariamente el rol efectivo; documentar ambos.

## Tarea 4. Auditoría de objetos (alcance selectivo)

```sql
-- Rol técnico sin LOGIN: identifica las relaciones que se auditarán.
CREATE ROLE c7_obj_audit NOLOGIN;
GRANT SELECT ON lab_c7_integrador.pedidos TO c7_obj_audit;
-- No conceder membresía de este rol a usuarios comerciales.
-- Desactivar auditoría de sesión solo en esta sesión para distinguir OBJECT.
SET pgaudit.log = 'none';
SET pgaudit.role = 'c7_obj_audit';
SELECT count(*) FROM lab_c7_integrador.pedidos WHERE region='Norte';
SELECT count(*) FROM lab_c7_integrador.clientes WHERE region='Norte';
-- Restaurar el alcance de la sesión; la auditoría base de la BD sigue configurada.
RESET pgaudit.role;
SET pgaudit.log = 'ddl,role,write';
RESET application_name;
```

Se espera un evento `OBJECT` para SELECT sobre pedidos y no para clientes por esta configuración de objeto. El rol de auditoría no debe utilizarse como identidad de aplicación. El ajuste de objeto es temporal; no se establece globalmente. Se conserva el rol para inspección de evidencias.

## Tarea 5. Consultar y proteger evidencias

Salir de psql y revisar `pg_lsclusters`. Si el clúster Debian usa su log estándar:

```bash
# Mostrar solo los últimos eventos de auditoría; no copiar todo el log a Git.
LOG=/var/log/postgresql/postgresql-18-main.log
if [ -r "$LOG" ]; then
  tail -n 300 "$LOG" | grep 'AUDIT:' | tail -n 30
fi
```

Si `logging_collector` está activo, usar la ruta devuelta por `pg_current_logfile()` (relativa a PGDATA si no es absoluta); si el destino es syslog u otro, consultar el mecanismo configurado. El formato típico incluye tipo SESSION/OBJECT, identificadores de sentencia, clase, comando, objeto y texto SQL; los campos dependen de la configuración. Registrar únicamente fragmentos anonimizados. Restringir permisos del log, rotar y exportar a un sistema de registros protegido según la política empresarial. No alterar propietarios o permisos del directorio de logs a ciegas.

## Resultado esperado y evidencias

| Operación | Clase esperada | Evidencia observada |
|---|---|---|
| SELECT pedidos | READ / SESSION | |
| UPDATE pedido | WRITE / SESSION | |
| CREATE TABLE | DDL / SESSION | |
| GRANT / REVOKE | ROLE / SESSION | |
| SELECT pedidos con rol auditor | READ / OBJECT | |
| ROLLBACK | Sin persistencia de cambios de prueba | |

**Reto:** comparar el número de eventos con `pgaudit.log_relation=on` y `off` en una sesión de prueba, usando una consulta JOIN de clientes y pedidos. Restaurar el parámetro con `RESET pgaudit.log_relation`. Explicar la relación entre detalle, almacenamiento y riesgo de exposición.

**Diagnóstico:** si el parámetro pgaudit no existe o la extensión falla, comprobar paquete y precarga. Si el clúster no inicia, revisar el log y recuperar el valor previo de `shared_preload_libraries` con ayuda del instructor; si se necesita restaurar `postgresql.auto.conf`, usar el respaldo de esta tarea solo si no hubo otros cambios posteriores. Si no hay eventos, verificar categoría, sesión nueva, destino de log y permisos. Conservar la extensión y la configuración base para 7.4 y 7.5; no mantener READ global en un entorno con carga elevada.

## Referencias bibliográficas (APA 7)

pgAudit Project. (s. f.). *PostgreSQL Audit Extension (pgAudit), rama REL_18_STABLE*. GitHub. https://github.com/pgaudit/pgaudit/tree/REL_18_STABLE

PostgreSQL Global Development Group. (s. f.-a). *Shared library preloading*. https://www.postgresql.org/docs/18/runtime-config-client.html#RUNTIME-CONFIG-CLIENT-PRELOAD

PostgreSQL Global Development Group. (s. f.-b). *Error reporting and logging*. https://www.postgresql.org/docs/18/runtime-config-logging.html

PostgreSQL Global Development Group. (s. f.-c). *ALTER SYSTEM*. https://www.postgresql.org/docs/18/sql-altersystem.html

[⬅️ Anterior](../Practica7-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-4/README.md)
