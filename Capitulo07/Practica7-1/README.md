# Práctica 7.1. Configuración Segura de PostgreSQL y SSL/TLS

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../../Capitulo06/Practica6-4/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-2/README.md)

## Objetivo

Configurar autenticación SCRAM-SHA-256, reglas de acceso y conexiones SSL/TLS; comprobar la identidad del servidor y conservar la continuidad de los reportes comerciales.

Duración sugerida: 60–75 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Reporte 6.4] --> B[Inventario y respaldo]
 B --> C[Certificados y HBA]
 C --> D[Pruebas TLS]
 D --> E[Evidencias]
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

## Continuidad con la práctica 6.4

Comercial Andina dispone de un reporte mensual con CTE y ventanas, una vista ordinaria y una materializada. Ahora necesita proteger las conexiones antes de delegar el acceso a los datos. El origen continúa siendo `lab_c6_integrador`; en 7.2 se creará una copia de trabajo para aplicar RLS sin modificar el origen.

```sql
-- Los cuatro objetos deben existir. NULL significa que falta un laboratorio previo.
SELECT to_regclass('lab_c6_integrador.clientes') AS clientes,
       to_regclass('lab_c6_integrador.pedidos') AS pedidos,
       to_regclass('lab_c6_integrador.v_reporte_mensual') AS vista,
       to_regclass('lab_c6_integrador.mv_reporte_mensual') AS materializada;
-- Comprobar la línea base de la práctica 6.4.
SELECT count(*) AS clientes FROM lab_c6_integrador.clientes;
SELECT count(*) AS pedidos FROM lab_c6_integrador.pedidos;
SELECT sum(cantidad) AS confirmados, sum(importe) AS importe
FROM lab_c6_integrador.v_reporte_mensual;
SELECT count(*) AS confirmados, sum(total) AS importe
FROM lab_c6_integrador.pedidos WHERE estado = 'CONFIRMADO';
```

En la carga original se esperan 10.000 clientes, 200.000 pedidos y 180.000 confirmados; ambos importes deben coincidir. Si los datos fueron modificados legítimamente, documentar la línea base real. No recrear ni truncar las tablas para forzar los números.

## Fundamentos técnicos

| Concepto | Función y límite |
|---|---|
| `listen_addresses` | Define interfaces TCP de escucha; requiere reinicio al cambiar. No sustituye un firewall. |
| `pg_hba.conf` | Selecciona la primera regla coincidente por tipo de conexión, base, rol y dirección; no hay fallback por contraseña incorrecta. |
| SCRAM-SHA-256 | Autenticación mediante desafío-respuesta; no cifra por sí misma el tráfico SQL. |
| TLS | Cifra el transporte; no cifra PGDATA, WAL ni respaldos. |
| `verify-full` | En clientes libpq, exige TLS y valida la CA y el nombre/IP del servidor. |
| `CONNECT` | Privilegio de base de datos; no concede acceso a tablas. |

Analogía: la red es la puerta del edificio, HBA es la recepción, SCRAM comprueba la credencial y TLS protege la conversación. Los permisos sobre objetos se revisan después.

## Tarea 1. Inventario de configuración y rol de conexión

```sql
-- Identificar archivos y configuración efectivos antes de modificarlos.
SHOW config_file;
SHOW hba_file;
SHOW listen_addresses;
SHOW port;
SHOW ssl;
SHOW ssl_cert_file;
SHOW ssl_key_file;
SHOW ssl_min_protocol_version;
SHOW password_encryption;
-- Identificar si existen valores de ALTER SYSTEM u otros archivos incluidos.
SELECT name, setting, source, sourcefile, pending_restart
FROM pg_settings
WHERE name IN ('listen_addresses','ssl','ssl_cert_file','ssl_key_file',
               'ssl_min_protocol_version','password_encryption');
-- Revisar reglas actuales y posibles errores.
SELECT rule_number, type, database, user_name, address, auth_method, error
FROM pg_hba_file_rules ORDER BY rule_number NULLS LAST;
-- Crear una identidad de laboratorio sin privilegios administrativos.
CREATE ROLE c7_conexion LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE
  NOREPLICATION NOBYPASSRLS CONNECTION LIMIT 3;
GRANT CONNECT ON DATABASE lab_storage TO c7_conexion;
-- Solo afecta la generación de la contraseña en esta sesión.
SET password_encryption = 'scram-sha-256';
```

En **psql**, asignar una contraseña nueva, no reutilizada, de forma interactiva. No escribirla en Git ni en el editor SQL.

```text
\password c7_conexion
```

```sql
-- Verificar el tipo de verificador sin imprimir el hash de la contraseña.
SELECT rolname, rolpassword LIKE 'SCRAM-SHA-256$%' AS usa_scram
FROM pg_authid WHERE rolname = 'c7_conexion';
-- No se conceden permisos sobre las tablas del capítulo 6.
SELECT has_table_privilege('c7_conexion',
 'lab_c6_integrador.pedidos','SELECT') AS acceso_directo;
```

Esperar `true` para SCRAM y `false` para acceso directo en la configuración original. Si aparece `true`, revisar concesiones a PUBLIC y membresías existentes; no revocar permisos de otros laboratorios sin autorización.

## Tarea 2. Generar una CA y un certificado de servidor de laboratorio

**Precaución:** esta tarea cambia TLS del clúster principal, por lo que afecta a todos los clientes que validan el certificado. Ejecutar en ventana de laboratorio. Mantener la sesión local disponible. No sustituir certificados corporativos. Los ejemplos usan las rutas Debian estándar; si `SHOW config_file` o `SHOW hba_file` devuelve otra ruta, ajustar las variables antes de seguir. Si `pg_settings.sourcefile` indica una sobreescritura en `postgresql.auto.conf` u otro archivo, resolverla con el instructor antes de continuar. No cambiar `listen_addresses` si ya permite el acceso TCP local; si no escucha en loopback, coordinar un cambio y reinicio conservando las interfaces necesarias para Docker.

Salir de psql con `\q` y ejecutar los siguientes bloques en **la misma sesión Bash como root**.

```bash
# Comprobar herramientas y rutas; no instalar paquetes sin autorización.
command -v openssl
command -v pg_conftool
CONF=/etc/postgresql/18/main/postgresql.conf
HBA=/etc/postgresql/18/main/pg_hba.conf
TLS=/etc/postgresql/18/main/c7-tls
# Respaldo único, privado y fechado. Anotar la ruta que se imprime.
BACKUP=$(mktemp -d /root/c7-seguridad-XXXXXX)
chmod 700 "$BACKUP"
cp -p "$CONF" "$HBA" "$BACKUP/"
printf 'Respaldo: %s\n' "$BACKUP"
# Crear un directorio nuevo; si ya existe, detenerse y revisar antes de sobrescribir.
ls -ld "$TLS" 2>/dev/null || true
```

Si `TLS` ya existe, no repetir la generación; comprobar los certificados existentes o restaurar primero la configuración anterior. Si no existe, continuar:

```bash
# Directorio público de certificados, con escritura restringida a root.
install -d -o root -g root -m 755 "$TLS"
# La clave de la CA queda fuera de PGDATA, en el directorio privado de root.
umask 077
openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 365 \
  -keyout "$BACKUP/ca.key" -out "$BACKUP/ca.crt" \
  -subj '/CN=Comercial Andina CA Laboratorio' \
  -addext 'basicConstraints=critical,CA:TRUE' \
  -addext 'keyUsage=critical,keyCertSign,cRLSign'
# Crear clave privada y solicitud del certificado del servidor.
openssl req -new -newkey rsa:3072 -nodes \
  -keyout "$BACKUP/server.key" -out "$BACKUP/server.csr" \
  -subj '/CN=localhost'
# SAN permite validar tanto localhost como 127.0.0.1.
printf '%s\n' 'basicConstraints=critical,CA:FALSE' \
  'keyUsage=critical,digitalSignature,keyEncipherment' \
  'extendedKeyUsage=serverAuth' \
  'subjectAltName=DNS:localhost,IP:127.0.0.1' > "$BACKUP/server.ext"
openssl x509 -req -in "$BACKUP/server.csr" \
  -CA "$BACKUP/ca.crt" -CAkey "$BACKUP/ca.key" -CAcreateserial \
  -out "$BACKUP/server.crt" -days 90 -sha256 -extfile "$BACKUP/server.ext"
# Verificar la firma antes de instalar el certificado.
openssl verify -CAfile "$BACKUP/ca.crt" "$BACKUP/server.crt"
openssl x509 -in "$BACKUP/server.crt" -noout -subject -issuer -dates -ext subjectAltName
# La clave del servidor solo debe ser legible por postgres.
install -o postgres -g postgres -m 600 "$BACKUP/server.key" "$TLS/server.key"
install -o root -g root -m 644 "$BACKUP/server.crt" "$TLS/server.crt"
install -o root -g root -m 644 "$BACKUP/ca.crt" "$TLS/ca.crt"
```

La CA es privada y exclusiva de esta práctica. Las claves generadas sin frase de paso son solo para el laboratorio; en producción aplicar la política de custodia y protección de claves. No distribuir `ca.key` ni `server.key`. El certificado público de la CA es el único archivo que se entrega al cliente para verificar confianza.

## Tarea 3. Activar TLS y delimitar el acceso de c7_conexion

```bash
# pg_conftool edita la configuración del clúster Debian indicado.
pg_conftool 18 main set ssl on
pg_conftool 18 main set ssl_cert_file "$TLS/server.crt"
pg_conftool 18 main set ssl_key_file "$TLS/server.key"
# No reducir una política previa que ya exige TLS 1.3.
MIN_TLS=$(runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -c 'SHOW ssl_min_protocol_version;')
if [ "$MIN_TLS" != 'TLSv1.3' ]; then
  pg_conftool 18 main set ssl_min_protocol_version TLSv1.2
fi
# Anteponer reglas específicas sin eliminar las reglas de otros laboratorios.
# Solo c7_conexion se ve afectado por estos rechazos.
TMP=$(mktemp)
{
  printf '%s\n' '# BEGIN C7 TLS LAB' \
    'hostssl lab_storage c7_conexion 127.0.0.1/32 scram-sha-256' \
    'host all c7_conexion 0.0.0.0/0 reject' \
    'host all c7_conexion ::/0 reject' \
    'local all c7_conexion reject' '# END C7 TLS LAB'
  cat "$HBA"
} > "$TMP"
# Conservar propietario y permisos del archivo original.
cat "$TMP" > "$HBA"
rm "$TMP"
# Validar archivos antes de recargar; si hay errores, restaurar desde BACKUP.
runuser -u postgres -- psql -X -p 5432 -d lab_storage -c \
  "SELECT line_number,error FROM pg_hba_file_rules WHERE error IS NOT NULL;"
runuser -u postgres -- psql -X -p 5432 -d lab_storage -c \
  "SELECT sourcefile,sourceline,name,error FROM pg_file_settings WHERE error IS NOT NULL;"
```

Ambas consultas deben devolver cero filas. Si no es así, corregir o restaurar antes de ejecutar:

```bash
# TLS y HBA admiten recarga; no se modifica listen_addresses en este ejercicio.
pg_ctlcluster 18 main reload
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -c 'SHOW ssl;'
runuser -u postgres -- psql -X -p 5432 -d lab_storage -c 'SHOW ssl_cert_file;'
```

Esperar `on` y la ruta del certificado nuevo. Consultar el log si la recarga no aplica. Si se cambió una opción que requiere reinicio, coordinarlo; no reiniciar indiscriminadamente.

## Tarea 4. Pruebas positivas y negativas de conexión

Ejecutar en Bash, no en el editor SQL. Cada comando solicita la contraseña de `c7_conexion` si corresponde.

```bash
# Caso positivo: valida CA, nombre y cifrado. -W solicita la contraseña.
psql -X -W "host=localhost hostaddr=127.0.0.1 port=5432 dbname=lab_storage user=c7_conexion sslmode=verify-full gssencmode=disable sslrootcert=$TLS/ca.crt" \
  -c "SELECT current_user,inet_client_addr(),ssl,version,cipher FROM pg_stat_ssl WHERE pid=pg_backend_pid();"
# Caso negativo: sin TLS debe ser rechazado por HBA.
psql -X "host=127.0.0.1 port=5432 dbname=lab_storage user=c7_conexion sslmode=disable" -c 'SELECT 1;'
# Caso negativo: misma IP, nombre que no figura en el certificado.
psql -X "host=nombre-invalido hostaddr=127.0.0.1 port=5432 dbname=lab_storage user=c7_conexion sslmode=verify-full gssencmode=disable sslrootcert=$TLS/ca.crt" -c 'SELECT 1;'
# Caso negativo: conexión local por socket del rol de prueba.
psql -X -p 5432 -U c7_conexion -d lab_storage -c 'SELECT 1;'
```

El primero devuelve `ssl = true`, versión TLS y cifrado negociado. Los otros tres deben fallar. Una contraseña incorrecta también debe fallar sin intentar otra regla HBA. Los fallos esperados no son errores del laboratorio; registrar el mensaje, sin contraseñas ni claves.

### Reto opcional: conexión desde DBeaver

La regla anterior autoriza únicamente loopback dentro del contenedor. Si se requiere DBeaver con `c7_conexion`, identificar primero la IP real del cliente vista por PostgreSQL mediante una conexión administrativa existente (`SELECT inet_client_addr();`). Añadir una regla `hostssl lab_storage c7_conexion <IP_REAL>/32 scram-sha-256` **antes** del rechazo IPv4, o `/128` si es IPv6; sustituir el marcador, validar y recargar. No autorizar redes completas por comodidad. Copiar solo la CA al anfitrión:

```powershell
docker cp postgres-ca-debian13-lab:/etc/postgresql/18/main/c7-tls/ca.crt ./c7-ca.crt
```

Configurar DBeaver con host `localhost`, puerto `55432`, base `lab_storage`, usuario `c7_conexion`, modo SSL `verify-full` y CA pública `c7-ca.crt` en las propiedades SSL del controlador PostgreSQL. La interfaz puede variar según la versión. Confirmar `pg_stat_ssl` desde esa conexión. No desactivar la validación para resolver un error de confianza.

## Resultado esperado y evidencias

| Prueba | Resultado esperado | Resultado observado |
|---|---|---|
| Línea base 6.4 | Conteos e importes coherentes | |
| SCRAM | Verificador SCRAM, sin mostrar hash | |
| TLS con CA y nombre correctos | Conexión exitosa y `ssl=true` | |
| TLS deshabilitado | Rechazo HBA | |
| Nombre incorrecto | Fallo de validación del certificado | |
| Acceso directo a pedidos C6 | No concedido | |

## Diagnóstico y recuperación

- `connection refused`: revisar `pg_lsclusters`, puerto, `listen_addresses` y publicación Docker; no cambiar Compose.
- `no pg_hba.conf entry` o `pg_hba.conf rejects connection`: revisar tipo de regla, orden, IP real y modo TLS.
- Error de certificado: revisar CA, SAN, fecha de validez y reloj; no usar `sslmode=disable` como solución.
- Error de clave privada: verificar propietario postgres y permisos 600.
- Si la configuración impide trabajar, restaurar los archivos respaldados desde la ruta real anotada en Tarea 2, como root, y recargar. Esto revierte únicamente la configuración guardada, no elimina datos. No restaurar sobre cambios legítimos posteriores sin revisarlos.

```bash
# Solo en caso de recuperación autorizada, en la misma sesión Bash.
# Si se abrió otra sesión, reasignar BACKUP, CONF y HBA a las rutas reales.
cp -p "$BACKUP/postgresql.conf" "$CONF"
cp -p "$BACKUP/pg_hba.conf" "$HBA"
pg_ctlcluster 18 main reload
```

Conservar el rol de prueba, la CA pública y las evidencias para el capítulo. No publicar claves ni archivos de configuración completos en Git. Si se restaura TLS, registrar que el control ya no está activo.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Client authentication*. https://www.postgresql.org/docs/18/client-authentication.html

PostgreSQL Global Development Group. (s. f.-b). *The pg_hba.conf file*. https://www.postgresql.org/docs/18/auth-pg-hba-conf.html

PostgreSQL Global Development Group. (s. f.-c). *Secure TCP/IP connections with SSL*. https://www.postgresql.org/docs/18/ssl-tcp.html

PostgreSQL Global Development Group. (s. f.-d). *SSL support (libpq)*. https://www.postgresql.org/docs/18/libpq-ssl.html

PostgreSQL Global Development Group. (s. f.-e). *Password authentication*. https://www.postgresql.org/docs/18/auth-password.html

[⬅️ Anterior](../../Capitulo06/Practica6-4/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-2/README.md)
