# Práctica 9.4. Implementación de Dashboards de Monitoreo
<!-- {% raw %} -->

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica9-3/README.md) · [Índice](../README.md) · [Siguiente · Práctica 10.1 ➡️](../../Capitulo10/Practica10-1/README.md)

## Objetivo

Desplegar PostgreSQL Exporter, Prometheus y Grafana, validar la cadena de recolección y construir un tablero operativo que combine métricas del motor con la frescura del DW de 8.5, mediante identidades de mínimo privilegio y TLS verificado.

Duración sugerida: 60 minutos. Preparar imágenes y CA antes de clase si se dispone de una sola hora.

## Caso empresarial y fundamentos

Comercial Andina necesita pasar de informes puntuales (9.3) a observabilidad continua. Prometheus almacena series temporales; Grafana consulta y visualiza las fuentes; el exporter traduce estadísticas PostgreSQL a métricas. Ninguna herramienta sustituye el diagnóstico de 9.1/9.2. El tablero comercial de 8.5 mide el negocio; el de C9 mide el servicio que lo soporta.

| Concepto | Aplicación |
|---|---|
| Exporter | Consulta estadísticas y expone `/metrics`; no almacena el histórico. |
| Scrape | Captura periódica de un endpoint; `up` indica éxito de captura. |
| Counter / gauge | Contador acumulado (usar rate/increase) / valor instantáneo. |
| PromQL | Lenguaje de consulta de series; elegir ventana mayor que varios scrapes. |
| Datasource | Fuente Prometheus o PostgreSQL de Grafana. |
| SLI / SLO | Indicador medible / objetivo de servicio en una ventana. |
| Alerta | Condición, persistencia, severidad y responsable; No Data no es cero. |
| Frescura | Tiempo desde publicación y estado del último lote de 8.5. |

```mermaid
flowchart LR
 subgraph OLD[Contenedor PostgreSQL existente]
  PG[lab_storage 5432]
  DW[Vista de frescura C8]
  PG --- DW
 end
 subgraph MON[Red Docker c9-monitor]
  E[c9-exporter 9187]
  P[c9-prometheus 9090]
  G[c9-grafana 3000]
 end
 E -->|SQL TLS verify-full| PG
 P -->|HTTP scrape| E
 G -->|PromQL| P
 G -->|SQL TLS verify-full| DW
 P --> A[Reglas de alerta]
 U[Anfitrión Windows] -->|127.0.0.1:9090| P
 U -->|127.0.0.1:3000| G
```

No se crea una nueva imagen ni un segundo clúster. Se usan tres imágenes existentes, red Docker adicional y volúmenes nombrados. El exporter no publica puerto al anfitrión. Prometheus y Grafana se publican solo en loopback. El HTTP interno es exclusivamente didáctico; producción requiere protección adicional. Alertmanager y Node Exporter no son obligatorios: las reglas se prueban en Prometheus sin notificaciones, y CPU/RAM se consultan aparte con `docker stats`.

## Tarea 1. Preparar PostgreSQL e identidades

**PowerShell:**

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

**Bash:**

```bash
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

**SQL (primera ejecución, si existen roles revisar atributos y membresías antes de continuar):**

```sql
SELECT current_database(),current_setting('server_version'),pg_is_in_recovery();
SELECT * FROM lab_c9_monitoreo.v_frescura;
SHOW ssl;
SHOW listen_addresses;
SHOW shared_preload_libraries;
-- Identidades separadas: exporter observa estadísticas, Grafana SQL solo agregados aprobados.
CREATE ROLE c9_exporter LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE ROLE c9_dashboard LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT CONNECT ON DATABASE lab_storage TO c9_exporter,c9_dashboard;
GRANT pg_monitor TO c9_exporter;
GRANT USAGE ON SCHEMA lab_c9_monitoreo TO c9_dashboard;
GRANT SELECT ON lab_c9_monitoreo.v_frescura TO c9_dashboard;
-- Identidad sin LOGIN para encapsular únicamente el número de sesiones bloqueadas.
CREATE ROLE c9_metricas_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
GRANT pg_read_all_stats TO c9_metricas_owner;
GRANT USAGE ON SCHEMA lab_c9_monitoreo TO c9_metricas_owner;
BEGIN;
CREATE FUNCTION lab_c9_monitoreo.bloqueados() RETURNS bigint
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog,pg_temp AS $$
 SELECT count(*) FROM pg_catalog.pg_stat_activity a
 WHERE a.datname=current_database() AND a.backend_type='client backend'
 AND cardinality(pg_catalog.pg_blocking_pids(a.pid))>0;
$$;
REVOKE ALL ON FUNCTION lab_c9_monitoreo.bloqueados() FROM PUBLIC;
ALTER FUNCTION lab_c9_monitoreo.bloqueados() OWNER TO c9_metricas_owner;
GRANT EXECUTE ON FUNCTION lab_c9_monitoreo.bloqueados() TO c9_dashboard;
COMMIT;
-- Contraseñas distintas y robustas; no escribirlas en SQL ni en Git.
SET password_encryption='scram-sha-256';
```

En psql ejecutar `\password c9_exporter` y `\password c9_dashboard` (dos contraseñas diferentes, guardar en gestor local). Para el exporter utilizar una contraseña aleatoria de al menos 24 caracteres alfanuméricos para facilitar el env file del laboratorio. `\password` evita escribir el secreto en la sentencia SQL del historial. No utilizar la contraseña del superusuario.

```sql
-- Comprobar que no se concedieron privilegios sobre hechos o pedidos protegidos.
SELECT r,has_table_privilege(r,'lab_c8_dw.fact_pedido','SELECT') AS detalle_dw,
 has_table_privilege(r,'lab_c7_integrador.pedidos','SELECT') AS pedidos_c7,
 pg_has_role(r,'pg_monitor','MEMBER') AS monitor
FROM (VALUES('c9_exporter'),('c9_dashboard')) AS t(r);
SET ROLE c9_dashboard;
SELECT * FROM lab_c9_monitoreo.v_frescura;
SELECT lab_c9_monitoreo.bloqueados();
RESET ROLE;
```

Esperar `detalle_dw=false`, `pedidos_c7=false` para ambos; `monitor=true` solo para exporter. Si no, revisar privilegios PUBLIC y membresías, no avanzar hasta resolver. pg_monitor permite observar estadísticas potencialmente sensibles (incluido texto de consultas); no concederlo a Grafana SQL ni a usuarios comerciales. La función SECURITY DEFINER tiene propietario sin LOGIN, sin acceso a hechos, search_path fijo y devuelve solo un conteo; no recibe SQL dinámico. No conceder CREATE en el esquema a los roles de servicio. Consultar bloqueos con una frecuencia moderada.

Prueba negativa en psql aparte (sin ON_ERROR_STOP o ejecutar por separado): `BEGIN; SET LOCAL ROLE c9_dashboard; SELECT * FROM lab_c8_dw.fact_pedido;` debe fallar 42501; ejecutar `ROLLBACK;`. Repetir con c9_exporter. No ampliar permisos para hacer pasar la prueba.

## Tarea 2. Preparar red Docker y certificado TLS

### 2.1. Descargar imágenes y conectar la red (PowerShell anfitrión)

Salir de psql y del contenedor, o usar otra terminal PowerShell. Los nombres son exclusivos de C9. Comprobar que no existen antes de crear; si ya existen, inspeccionar y reutilizar únicamente los del laboratorio. No ejecutar `docker system prune`.

```powershell
# Versiones de referencia; validar disponibilidad y compatibilidad antes de clase.
$PG = 'postgres-ca-debian13-lab'
$ExporterImage = 'quay.io/prometheuscommunity/postgres-exporter:v0.17.1'
$PromImage = 'prom/prometheus:v3.5.0'
$GrafanaImage = 'grafana/grafana:12.1.0'
docker ps -a
docker network ls
Get-NetTCPConnection -State Listen -LocalPort 9090,3000 -ErrorAction SilentlyContinue
docker pull $ExporterImage
docker pull $PromImage
docker pull $GrafanaImage
# Si falla un pull, detenerse; elegir un tag aprobado y documentar el cambio.
docker image inspect $ExporterImage --format '{{json .RepoDigests}}'
docker image inspect $PromImage --format '{{json .RepoDigests}}'
docker image inspect $GrafanaImage --format '{{json .RepoDigests}}'
# Docker asigna una subred libre; no se presupone una IP fija.
docker network create --driver bridge c9-monitor
docker network connect --alias c9-postgres c9-monitor $PG
docker network inspect c9-monitor
```

Si 9090 o 3000 están ocupados, seleccionar otros puertos locales (por ejemplo 19090/13000) y adaptar URLs; no detener servicios ajenos. El alias `c9-postgres` existe solo en la red C9. No se modifica Compose ni se recrea PostgreSQL. La conexión a la red se conserva al reiniciar el contenedor, pero puede perderse si se recrea. El servidor debe escuchar en la interfaz de esta red: si `listen_addresses` es `*` o incluye la IP nueva, no cambiarlo; si solo escucha loopback o IPs antiguas, coordinar con el instructor un cambio que conserve las interfaces previas y añada la nueva, con respaldo y reinicio controlado (parámetro postmaster). No abrir HBA a toda la red por comodidad.

### 2.2. Validar el certificado existente (Bash dentro de PostgreSQL)

El certificado generado en 7.1 incluye `DNS:localhost,IP:127.0.0.1`. Los contenedores nuevos se conectarán a `c9-postgres`, por lo que `verify-full` exige ese nombre en el SAN. No usar `sslmode=require` o `disable` como atajo. Si ya existe un certificado válido para ese alias, saltar la emisión y utilizar su CA pública. Si se usa un certificado corporativo o distinto al original C7, solicitar al responsable una emisión aprobada que conserve los SAN anteriores; no sustituirlo con este ejemplo.

```bash
# Dentro del contenedor original, como root.
TLS=/etc/postgresql/18/main/c7-tls
q() { runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -v ON_ERROR_STOP=1 -c "$1"; }
q 'SHOW ssl;'
q 'SHOW ssl_cert_file;'
q 'SHOW ssl_key_file;'
openssl x509 -in "$TLS/server.crt" -noout -subject -issuer -dates -ext subjectAltName
openssl verify -CAfile "$TLS/ca.crt" "$TLS/server.crt"
# Si este comando ya es exitoso, no hace falta emitir un certificado nuevo.
openssl verify -CAfile "$TLS/ca.crt" -verify_hostname c9-postgres "$TLS/server.crt"
```

Continuar con la emisión solo si las rutas coinciden con C7, la CA es la original y los SAN existentes son exclusivamente localhost/127.0.0.1. El fallo de nombre antes de emitir es esperado. Si el certificado expiró, la CA no coincide o hay SAN adicionales, resolver con el instructor. La clave privada de la CA se guardó en el directorio `/root/c7-seguridad-...` de 7.1; nunca copiarla al anfitrión.

```bash
# Localizar candidatos sin mostrar contenido de claves.
find /root -maxdepth 2 -path '/root/c7-seguridad-*/ca.key' -print
read -r -p 'Directorio de respaldo C7 que contiene ca.key y ca.crt: ' CA_BACKUP
# Comprobar que es la CA pública exacta de C7; detenerse si difiere.
openssl x509 -in "$CA_BACKUP/ca.crt" -noout -fingerprint -sha256
openssl x509 -in "$TLS/ca.crt" -noout -fingerprint -sha256
# Deben coincidir también las claves públicas derivadas de CA y su clave privada.
openssl x509 -in "$CA_BACKUP/ca.crt" -pubkey -noout | openssl sha256
openssl pkey -in "$CA_BACKUP/ca.key" -pubout | openssl sha256
```

**Punto de control:** comparar huellas y detenerse si no coinciden. Verificar que la CA no vence durante la práctica. No generar una CA nueva porque rompería la confianza de clientes C7. El siguiente bloque reutiliza la clave privada del servidor, conserva los SAN anteriores y añade solo el alias C9. No altera `ssl_key_file` ni la CA.

```bash
umask 077
CERT_BACKUP=$(mktemp -d /root/c9-tls-XXXXXX)
cp -p "$TLS/server.crt" "$CERT_BACKUP/server.crt.anterior"
# Solicitud con la clave del servidor existente; no exportarla.
openssl req -new -key "$TLS/server.key" -out "$CERT_BACKUP/server.csr" -subj '/CN=localhost'
printf '%s\n' 'basicConstraints=critical,CA:FALSE' \
 'keyUsage=critical,digitalSignature,keyEncipherment' \
 'extendedKeyUsage=serverAuth' \
 'subjectAltName=DNS:localhost,IP:127.0.0.1,DNS:c9-postgres' > "$CERT_BACKUP/server.ext"
# Serial aleatorio y validez didáctica de 90 días (limitada por la CA).
openssl x509 -req -in "$CERT_BACKUP/server.csr" -CA "$CA_BACKUP/ca.crt" \
 -CAkey "$CA_BACKUP/ca.key" -set_serial "0x$(openssl rand -hex 16)" \
 -days 90 -sha256 -extfile "$CERT_BACKUP/server.ext" -out "$CERT_BACKUP/server.crt.nuevo"
# Las tres comprobaciones deben ser exitosas antes de instalar.
openssl verify -CAfile "$TLS/ca.crt" -verify_hostname localhost "$CERT_BACKUP/server.crt.nuevo"
openssl verify -CAfile "$TLS/ca.crt" -verify_ip 127.0.0.1 "$CERT_BACKUP/server.crt.nuevo"
openssl verify -CAfile "$TLS/ca.crt" -verify_hostname c9-postgres "$CERT_BACKUP/server.crt.nuevo"
```

Solo tras verificar las tres identidades:

```bash
# C7 instaló server.crt como root:root 0644; conservar esa política.
install -o root -g root -m 644 "$CERT_BACKUP/server.crt.nuevo" "$TLS/server.crt"
pg_ctlcluster 18 main reload
printf 'Respaldo certificado: %s\n' "$CERT_BACKUP"
# Comprobar certificado realmente servido, no solo el archivo en disco.
openssl s_client -starttls postgres -connect 127.0.0.1:5432 \
 -servername c9-postgres -verify_hostname c9-postgres -verify_return_error \
 -CAfile "$TLS/ca.crt" </dev/null 2>&1 | grep -E 'Verification|Verify return code'
```

Esperar verificación OK. Si falla, revisar log y restaurar con `cp -p "$CERT_BACKUP/server.crt.anterior" "$TLS/server.crt"` y `pg_ctlcluster 18 main reload`. Mantener sesión administrativa local. Comprobar conexiones C7 y C8; no cambiar su CA ni HBA. La emisión se hace una vez; no repetir por cada reinicio.

## Tarea 3. Crear contenedores, credenciales y reglas HBA

### 3.1. Preparar archivos de ejecución (PowerShell anfitrión)

Los archivos YAML y env se generan localmente a partir de este README, no se entregan scripts adicionales. Mantenerlos fuera del repositorio, en el perfil privado del usuario. Usar la misma terminal PowerShell para conservar variables.

```powershell
$PG = 'postgres-ca-debian13-lab'
$ExporterImage = 'quay.io/prometheuscommunity/postgres-exporter:v0.17.1'
$PromImage = 'prom/prometheus:v3.5.0'
$GrafanaImage = 'grafana/grafana:12.1.0'
$Work = Join-Path $env:LOCALAPPDATA 'Netec-C9-Monitoreo'
$PromDir = Join-Path $Work 'prometheus'
New-Item -ItemType Directory -Force -Path $Work,$PromDir | Out-Null
# Copiar SOLO la CA pública; no copiar server.key ni ca.key.
docker cp "${PG}:/etc/postgresql/18/main/c7-tls/ca.crt" (Join-Path $Work 'ca.crt')
# Revisar permisos locales; el directorio no debe ser compartido.
Get-Acl $Work | Format-List Owner,AccessToString
$Utf8 = New-Object System.Text.UTF8Encoding($false)
# La contraseña debe ser exactamente la establecida con \password c9_exporter.
$Secure = Read-Host 'Contraseña c9_exporter' -AsSecureString
$Ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
try { $Pass = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($Ptr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($Ptr) }
if ($Pass -notmatch '^[A-Za-z0-9]{24,}$') { throw 'Usar contraseña alfanumérica aleatoria de al menos 24 caracteres para este ejemplo.' }
$EnvFile = Join-Path $Work 'exporter.env'
$EnvLines = @(
 'DATA_SOURCE_URI=c9-postgres:5432/lab_storage?sslmode=verify-full&sslrootcert=/etc/c9/ca.crt',
 'DATA_SOURCE_USER=c9_exporter',
 "DATA_SOURCE_PASS=$Pass"
)
[IO.File]::WriteAllLines($EnvFile,$EnvLines,$Utf8)
Remove-Variable Pass,Secure,EnvLines
```

El env file es temporal y privado. Docker conserva variables en metadatos del contenedor accesibles a administradores Docker; no es un almacén de secretos de producción. En producción usar gestor de secretos o archivo de contraseña montado con permisos adecuados y mecanismo soportado por la versión del exporter. No mostrar `docker inspect` completo del exporter ni capturar credenciales.

### 3.2. Iniciar exporter y Grafana (PowerShell)

```powershell
# No publicar 9187 al host. El exporter puede fallar al consultar hasta configurar HBA.
docker run -d --name c9-exporter --network c9-monitor --restart unless-stopped --env-file $EnvFile --mount "type=bind,source=$Work\ca.crt,target=/etc/c9/ca.crt,readonly" $ExporterImage
if ($LASTEXITCODE -ne 0) { throw 'No se creó el exporter; revisar Docker antes de continuar.' }
# Eliminar el archivo temporal después de crear el contenedor; el secreto sigue en Docker.
Remove-Item -LiteralPath $EnvFile
# Persistencia del dashboard y configuración de Grafana.
docker volume create c9-grafana-data
docker run -d --name c9-grafana --network c9-monitor --restart unless-stopped -p 127.0.0.1:3000:3000 --mount type=volume,source=c9-grafana-data,target=/var/lib/grafana -e GF_USERS_ALLOW_SIGN_UP=false $GrafanaImage
# Obtener IPs reales, sin mostrar el entorno del exporter.
$ExpIP = (docker inspect --format '{{(index .NetworkSettings.Networks "c9-monitor").IPAddress}}' c9-exporter).Trim()
$GrafIP = (docker inspect --format '{{(index .NetworkSettings.Networks "c9-monitor").IPAddress}}' c9-grafana).Trim()
Write-Host "Exporter: $ExpIP; Grafana: $GrafIP"
docker ps --filter name=c9-
```

Anotar ambas IPv4. Si no están en ejecución o una IP está vacía, resolver antes de continuar. No usar las IP de ejemplos anteriores. Si se recrea un contenedor y cambia su IP, actualizar solo el bloque C9 del HBA; no ampliar a toda la subred.

### 3.3. Autorizar únicamente las dos identidades (Bash en PostgreSQL)

Abrir otra terminal `docker exec -it -u root postgres-ca-debian13-lab bash`. Mantener la conexión administrativa local. Este bloque antepone reglas específicas y rechazos para los dos roles; no toca las reglas C7/C8. Si ya existe un bloque C9, editar únicamente ese bloque con respaldo, no duplicarlo.

```bash
q() { runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -v ON_ERROR_STOP=1 -c "$1"; }
HBA=$(q 'SHOW hba_file;')
read -r -p 'IPv4 de c9-exporter observada en Docker: ' EXP_IP
read -r -p 'IPv4 de c9-grafana observada en Docker: ' GRAF_IP
# Comprobación básica de forma; confirmar octetos y pertenencia a la red inspeccionada.
if [[ "$EXP_IP" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ && "$GRAF_IP" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] \
 && ! grep -q '^# BEGIN C9 MONITOR' "$HBA"; then
  umask 077
  HBA_BACKUP=$(mktemp -d /root/c9-hba-XXXXXX)
  cp -p "$HBA" "$HBA_BACKUP/pg_hba.conf"
  TMP=$(mktemp)
  {
    printf '%s\n' '# BEGIN C9 MONITOR' \
      "hostssl lab_storage c9_exporter $EXP_IP/32 scram-sha-256" \
      "hostssl lab_storage c9_dashboard $GRAF_IP/32 scram-sha-256" \
      'host all c9_exporter,c9_dashboard 0.0.0.0/0 reject' \
      'host all c9_exporter,c9_dashboard ::/0 reject' \
      'local all c9_exporter,c9_dashboard reject' '# END C9 MONITOR'
    cat "$HBA"
  } > "$TMP"
  cat "$TMP" > "$HBA" # Conservar propietario y permisos del archivo original.
  rm "$TMP"
  printf 'Respaldo HBA: %s\n' "$HBA_BACKUP"
else
  echo 'IP inválida o bloque C9 existente; revisar manualmente antes de continuar.'
fi
q 'SELECT line_number,error FROM pg_hba_file_rules WHERE error IS NOT NULL;'
```

Si hay errores, restaurar `cp -p "$HBA_BACKUP/pg_hba.conf" "$HBA"` antes de recargar. Si el bloque no se creó, no usar una variable de respaldo inexistente. Revisar orden y reglas de los demás roles. Solo cuando no haya errores:

```bash
pg_ctlcluster 18 main reload
q "SELECT rule_number,type,database,user_name,address,auth_method FROM pg_hba_file_rules WHERE 'c9_exporter'=ANY(user_name) OR 'c9_dashboard'=ANY(user_name) ORDER BY rule_number;"
# curl se instaló en 9.3. Consultar desde la red interna, no publicar 9187.
curl -fsS --max-time 15 http://c9-exporter:9187/metrics | grep -E '^(pg_up|pg_stat_database_xact_commit|pg_stat_database_xact_rollback|pg_stat_activity_count)' | head -n 20
q "SELECT a.usename,a.client_addr,s.ssl,s.version FROM pg_stat_activity a JOIN pg_stat_ssl s USING(pid) WHERE a.usename IN ('c9_exporter','c9_dashboard');"
```

Esperar `pg_up 1` (si la versión lo expone) y métricas reales; una conexión puede ser breve y no aparecer en pg_stat_activity. El exporter utiliza TLS verify-full en su DSN; si hay fallo, revisar `docker logs --tail 50 c9-exporter` desde PowerShell (no compartir secretos). No confundir endpoint HTTP accesible con conexión SQL exitosa. Si no resuelve `c9-exporter`, comprobar que ambos contenedores pertenecen a la red. Si no escucha en la nueva interfaz, revisar `listen_addresses` como en 2.1. No desactivar TLS.

## Tarea 4. Configurar Prometheus y comprobar Targets

**PowerShell anfitrión:** crear los dos archivos de configuración desde los siguientes bloques. Los comentarios explican los parámetros. El intervalo de 15 s y retención de 7 días son valores de laboratorio, no estándares universales.

```powershell
$Work = Join-Path $env:LOCALAPPDATA 'Netec-C9-Monitoreo'
$PromDir = Join-Path $Work 'prometheus'
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$PromConfig = @'
global:
  scrape_interval: 15s       # Captura cada 15 segundos.
  evaluation_interval: 15s   # Evalúa reglas con la misma frecuencia.
rule_files:
  - /etc/prometheus/alertas.yml
scrape_configs:
  - job_name: postgresql
    scrape_timeout: 10s      # Menor que scrape_interval.
    static_configs:
      - targets: ['c9-exporter:9187']  # DNS de la red Docker, no localhost.
'@
$Rules = @'
groups:
  - name: c9_operacion
    rules:
      - alert: C9ExporterNoDisponible
        expr: up{job="postgresql"} == 0
        for: 30s
        labels:
          severity: warning
        annotations:
          summary: "Fallo de scrape del exporter; comprobar red y proceso"
      - alert: C9PostgreSQLNoConecta
        expr: pg_up{job="postgresql"} == 0
        for: 30s
        labels:
          severity: critical
        annotations:
          summary: "Exporter no conecta a PostgreSQL; revisar TLS, HBA y credenciales"
      - alert: C9SinSerieScrape
        expr: absent(up{job="postgresql"})
        for: 1m
        labels:
          severity: warning
        annotations:
          summary: "No existe serie up para el job; revisar configuración"
'@
[IO.File]::WriteAllText((Join-Path $PromDir 'prometheus.yml'),$PromConfig,$Utf8)
[IO.File]::WriteAllText((Join-Path $PromDir 'alertas.yml'),$Rules,$Utf8)
# Validar sintaxis con la misma imagen que ejecutará el servidor.
docker run --rm --entrypoint /bin/promtool --mount "type=bind,source=$PromDir,target=/etc/prometheus,readonly" $PromImage check config /etc/prometheus/prometheus.yml
if ($LASTEXITCODE -ne 0) { throw 'Configuración Prometheus inválida.' }
docker volume create c9-prom-data
docker run -d --name c9-prometheus --network c9-monitor --restart unless-stopped -p 127.0.0.1:9090:9090 --mount "type=bind,source=$PromDir,target=/etc/prometheus,readonly" --mount type=volume,source=c9-prom-data,target=/prometheus $PromImage --config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/prometheus --storage.tsdb.retention.time=7d --storage.tsdb.retention.size=1GB
```

La retención por tamaño/tiempo es orientativa; vigilar disco y no asumir un límite exacto de todo el volumen. Si la versión no expone `pg_up`, adaptar la segunda regla a la métrica de salud observada; no interpretar ausencia como éxito. Prometheus evalúa las reglas; no se configura Alertmanager, por lo que no hay envío de correo/Teams.

```powershell
# Esperar al menos dos scrapes; comprobar salud y datos reales.
Start-Sleep -Seconds 35
Invoke-WebRequest -UseBasicParsing http://localhost:9090/-/ready | Select-Object StatusCode
$Targets = Invoke-RestMethod http://localhost:9090/api/v1/targets
$Targets.data.activeTargets | Select-Object health,lastError,scrapeUrl
# Consultas instantáneas mediante API (sin depender de la interfaz gráfica).
foreach ($Expr in @('up{job="postgresql"}','pg_up{job="postgresql"}')) {
  $Uri = 'http://localhost:9090/api/v1/query?query=' + [Uri]::EscapeDataString($Expr)
  $Result = Invoke-RestMethod $Uri
  $Result.data.result | ConvertTo-Json -Depth 5
}
Start-Process 'http://localhost:9090/targets'
```

### Guía visual de validación (esquema ilustrativo, no captura real)

```text
Prometheus /targets
+-------------------------------+---------+------------+
| Endpoint                      | Health  | Last error |
| http://c9-exporter:9187/metrics| UP      | (vacío)    |
+-------------------------------+---------+------------+
PromQL: up{job="postgresql"}    -> 1
PromQL: pg_up{job="postgresql"} -> 1 (si se expone)
```

En la interfaz de Prometheus abrir la vista Targets y la de consultas (Graph/Query según versión). Ejecutar ambas expresiones. `up=1` indica scrape correcto; `pg_up=1` indica que el exporter pudo conectar. Si el primero es 1 y el segundo 0, revisar PostgreSQL, HBA, TLS o credenciales. Si una expresión devuelve vector vacío, comprobar nombre de métrica y etiquetas; no sustituir por cero. Capturar pantalla real solo cuando se observe el estado esperado.

## Tarea 5. Configurar Grafana y construir paneles

### 5.1. Abrir interfaz y configurar fuentes

```powershell
# Verificar servicio y abrir navegador local.
Invoke-RestMethod http://localhost:3000/api/health
Start-Process 'http://localhost:3000'
docker stats --no-stream postgres-ca-debian13-lab c9-exporter c9-prometheus c9-grafana
```

En una instalación nueva, Grafana OSS suele iniciar con `admin/admin`; cambiar inmediatamente la contraseña en el primer acceso. Si el volumen ya existe, usar las credenciales configuradas. No exponer el servicio fuera de localhost. Los nombres de menús pueden variar con la versión.

1. Ir a **Connections → Data sources → Add new data source → Prometheus**.
2. Nombre: `C9-Prometheus`; URL: `http://c9-prometheus:9090`. No usar `localhost:9090` dentro de Grafana: localhost sería su propio contenedor.
3. Guardar con **Save & test**; esperar confirmación de conexión.
4. Añadir fuente **PostgreSQL**, nombre `C9-Frescura-DW`, host `c9-postgres:5432`, base `lab_storage`, usuario `c9_dashboard`, contraseña definida en Tarea 1. Seleccionar TLS/SSL mode `verify-full` y cargar o pegar el certificado raíz público `ca.crt` en el campo de CA (método de certificado según versión). No habilitar autenticación de cliente por certificado, pues C9 usa SCRAM con TLS de servidor.
5. En Connection limits, si están disponibles, configurar Max open connections=5, Max idle connections=2 y Max lifetime=300 s para este laboratorio. Guardar con **Save & test**. Si falla el nombre, revisar SAN y alias; si falla confianza, revisar CA. No cambiar a un modo sin verificación. En PostgreSQL, comprobar `pg_stat_ssl` cuando exista una conexión de Grafana.

### 5.2. Definir indicadores y consultas

En Grafana, **Dashboards → New → New dashboard → Add visualization**. Elegir la fuente correspondiente y usar el editor Code para PromQL o SQL. Guardar como `Comercial Andina · Operación PostgreSQL 18`. Usar refresco de 30 s y ventana inicial de 15 min. Esperar al menos 2 minutos de muestras para `rate(...[2m])`.

| Panel | Fuente | Consulta / unidad | Visualización |
|---|---|---|---|
| Éxito de scrape | Prometheus | `up{job="postgresql"}` (0/1) | Stat |
| Conexión PostgreSQL | Prometheus | `pg_up{job="postgresql"}` (0/1, si existe) | Stat |
| Transacciones por segundo | Prometheus | `sum(rate(pg_stat_database_xact_commit{job="postgresql",datname="lab_storage"}[2m])) + sum(rate(pg_stat_database_xact_rollback{job="postgresql",datname="lab_storage"}[2m]))` | Time series, transacciones/s |
| Sesiones activas | Prometheus | `sum(pg_stat_activity_count{job="postgresql",datname="lab_storage",state="active"})` | Time series, sesiones |
| Bloqueados | PostgreSQL | `SELECT lab_c9_monitoreo.bloqueados() AS bloqueados;` | Stat, sesiones |
| Edad de publicación DW | PostgreSQL | SQL inferior, minutos | Stat |
| Último lote publicado | PostgreSQL | SQL inferior, 0/1 | Stat |

Los nombres de métricas y etiquetas dependen de versión/colectores. Antes de crear cada panel, ejecutar la expresión en Prometheus o consultar `/metrics` desde PostgreSQL; adaptar al nombre y etiquetas realmente observados. Si falta `pg_stat_activity_count`, comprobar colector soportado (`docker run --rm $ExporterImage --help`) y habilitarlo solo si está documentado; alternativamente usar `pg_stat_database_numbackends` como conexiones totales por base y renombrar el panel. No presentar conexiones totales como activas. No añadir `or vector(0)` para ocultar falta de datos.

```sql
-- Fuente C9-Frescura-DW, formato Table para Stat.
-- NULL/ausencia de fila significa falta de publicación, no cero minutos.
SELECT round(extract(epoch FROM clock_timestamp()-publicado_en)/60,2)::double precision AS minutos
FROM lab_c9_monitoreo.v_frescura;
-- Panel separado: 1=último lote publicado, 0=hay lote posterior sin publicar.
SELECT CASE WHEN ultimo_lote_publicado THEN 1 ELSE 0 END AS ultimo_lote
FROM lab_c9_monitoreo.v_frescura;
```

Configurar mapeos de valor: scrape/conexión 1=OK, 0=Fallo; último lote 1=Publicado, 0=Pendiente. No Data=Sin datos (gris o estado explícito), no OK. Para frescura usar un umbral ilustrativo de 60 minutos solo si se acuerda un SLO de publicación horaria; un DW histórico puede tener otro calendario. Para sesiones/bloqueos establecer línea base y persistencia antes de alertar. CPU y RAM no se calculan con estas consultas; `docker stats` es una observación puntual, no una serie histórica de Prometheus.

### 5.3. Diseño visual de referencia (ilustrativo)

```text
+--------------------------------------------------------------+
| Comercial Andina | Operación PostgreSQL 18 | Últimos 15 min  |
+--------------+--------------+---------------+----------------+
| Scrape       | Conexión BD  | Bloqueados    | Lote publicado |
| 1 = OK       | 1 = OK       | valor real    | 0/1 real       |
+-----------------------------+--------------------------------+
| TPS · serie temporal        | Sesiones activas · serie       |
| valores capturados          | valores capturados             |
+-----------------------------+--------------------------------+
| Minutos desde publicación DW | Estado de datos / No Data      |
+--------------------------------------------------------------+
```

No son mediciones reales ni una captura de Grafana. El estudiante debe generar el dashboard y guardar su propia evidencia. Mostrar unidades, intervalo y origen; evitar umbrales universales. No exportar un dashboard con credenciales ni datos sensibles.

## Tarea 6. Validar carga, bloqueo, alerta y recuperación

### 6.1. Carga y bloqueo controlados

En psql ejecutar varias veces el SELECT de 9.1 sobre `lab_c8_dw.v_kpi_mensual` y la materialización. Observar TPS y sesiones durante una ventana de varios scrapes. Para observar bloqueados, repetir A/B/C de 9.1 sobre `prueba_lock`, mantener B esperando hasta que Grafana actualice (máximo 60 s), y revertir ambas transacciones. Actualizar manualmente el panel si es necesario. No bloquear el DW. Esperar conteo mayor que cero durante la espera y retorno al valor de línea base después; si hay otras sesiones bloqueadas, investigar, no forzar cero.

### 6.2. Simular caída del exporter, no de PostgreSQL

**PowerShell:**

```powershell
# Detener únicamente el exporter del laboratorio.
docker stop c9-exporter
Start-Sleep -Seconds 65
# Ver reglas activas; debe aparecer C9ExporterNoDisponible en firing si se cumplieron intervalos.
(Invoke-RestMethod http://localhost:9090/api/v1/alerts).data.alerts | ConvertTo-Json -Depth 6
Start-Process 'http://localhost:9090/alerts'
# Recuperar el exporter y esperar nuevas capturas.
docker start c9-exporter
Start-Sleep -Seconds 45
(Invoke-RestMethod http://localhost:9090/api/v1/targets).data.activeTargets | Select-Object health,lastError
(Invoke-RestMethod http://localhost:9090/api/v1/alerts).data.alerts | ConvertTo-Json -Depth 6
```

Durante la caída `up=0`; las métricas SQL pueden quedar obsoletas o desaparecer. No afirmar que PostgreSQL cayó. La fuente SQL de Grafana debe seguir disponible. Después de recuperar, comprobar `up=1`, `pg_up=1` si existe y alerta ya no firing. Si aún no se cumple la ventana, esperar otro ciclo y revisar reglas. Si el exporter cambió IP, actualizar su regla HBA específica. No detener PostgreSQL para simular la alerta.

### 6.3. Comprobar continuidad C7/C8

```sql
-- Sesión administrativa local; no refrescar ni modificar el DW.
SELECT * FROM lab_c8_dw.v_frescura;
SELECT count(*) AS hechos FROM lab_c8_dw.fact_pedido;
SELECT sum(pedidos) AS confirmados FROM lab_c8_dw.mv_kpi_mensual;
SHOW ssl;
SHOW shared_preload_libraries;
SHOW pgaudit.log;
SET ROLE c7_ventas_norte;
SELECT count(*) AS ajenos FROM lab_c7_integrador.pedidos WHERE region<>'Norte';
RESET ROLE;
```

Comparar con la línea base de 9.1, no con números inventados. Esperar cero ajenos y controles C7 conservados. Registrar resultado real de la alerta y recuperación.

## Tarea 7. Operación, persistencia y diagnóstico

| Síntoma | Verificación | Acción |
|---|---|---|
| Target DOWN | `/targets`, `lastError`, docker ps | Revisar proceso, DNS y red; no abrir puertos públicos. |
| `up=1`, `pg_up=0` | Logs exporter, HBA, certificado | Corregir credenciales, IP o SAN; no desactivar TLS. |
| Grafana sin datos | Save & test, rango, PromQL | Revisar fuente y etiquetas, distinguir No Data. |
| TPS vacío | Métrica y muestras suficientes | Esperar varias capturas; ampliar ventana. |
| Frescura alta | `v_frescura`, calendario ETL | Escalar a responsable de publicación, no refrescar sin autorización. |
| Alerta no firing | `/rules`, intervalo y `for` | Esperar persistencia, revisar expresión y etiquetas. |
| Reinicio de contenedor | IP y red, volúmenes | Revisar HBA si cambia IP; preservar series y dashboard. |

**Detención normal (PowerShell):**

```powershell
# Conservar contenedores, configuración y volúmenes para el siguiente capítulo.
docker stop c9-grafana c9-prometheus c9-exporter
# Para reanudar, verificar primero que PostgreSQL esté online.
docker start c9-exporter c9-prometheus c9-grafana
docker ps --filter name=c9-
```

Los volúmenes nombrados conservan series y dashboards; el exporter no requiere volumen. No eliminar volúmenes al terminar. `--restart unless-stopped` permite recuperación tras reinicio del daemon salvo detención explícita. Si se decide retirar completamente C9, detener y eliminar solo los tres contenedores (`docker rm c9-grafana c9-prometheus c9-exporter` tras stop), desconectar `docker network disconnect c9-monitor postgres-ca-debian13-lab` y eliminar `docker network rm c9-monitor` cuando no tenga otros miembros. Conservar volúmenes salvo autorización explícita de borrado. En PostgreSQL retirar únicamente el bloque `# BEGIN C9 MONITOR` a `# END C9 MONITOR` con respaldo, validar HBA y recargar; revocar LOGIN de las dos identidades si ya no se usan. No restaurar un archivo completo antiguo si hubo cambios posteriores. El certificado con SAN adicional puede conservarse si está aprobado; si se retira, usar el respaldo C9 solo si sigue válido y no hubo cambios posteriores. No eliminar esquemas C7/C8/C9.

## Resultado esperado y evidencias

- Tres imágenes descargadas, contenedores y red verificados; sin modificar Compose/Dockerfile/entrypoint.
- Roles restringidos, TLS verify-full y pruebas negativas de acceso a datos.
- Targets UP, métricas observadas, fuentes Grafana conectadas y paneles con unidades.
- Frescura real del DW de 8.5, bloqueo controlado y alerta de caída del exporter recuperada.
- Capturas reales de `/targets`, consulta PromQL, Save & test, dashboard y alerta; no capturas simuladas como evidencia.
- Runbook de diagnóstico, responsable, acción y verificación; datos y seguridad previos conservados.

**Reto:** diseñar SLO de disponibilidad y frescura, diferenciar éxito de scrape de prueba de servicio y proponer integración de Alertmanager y Node Exporter/cAdvisor con autenticación y TLS. Explicar qué señales adicionales se requieren para p95 de latencia. No desplegar esos componentes ni enviar notificaciones reales sin autorización.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Predefined roles*. https://www.postgresql.org/docs/18/predefined-roles.html

PostgreSQL Global Development Group. (s. f.-b). *The pg_hba.conf file*. https://www.postgresql.org/docs/18/auth-pg-hba-conf.html

PostgreSQL Global Development Group. (s. f.-c). *SSL support*. https://www.postgresql.org/docs/18/libpq-ssl.html

Prometheus Community. (s. f.). *PostgreSQL exporter*. GitHub. https://github.com/prometheus-community/postgres_exporter

Prometheus Authors. (s. f.-a). *Configuration*. https://prometheus.io/docs/prometheus/latest/configuration/configuration/

Prometheus Authors. (s. f.-b). *Query functions*. https://prometheus.io/docs/prometheus/latest/querying/functions/

Prometheus Authors. (s. f.-c). *Alerting rules*. https://prometheus.io/docs/prometheus/latest/configuration/alerting_rules/

Grafana Labs. (s. f.-a). *Prometheus data source*. https://grafana.com/docs/grafana/latest/datasources/prometheus/

Grafana Labs. (s. f.-b). *PostgreSQL data source*. https://grafana.com/docs/grafana/latest/datasources/postgres/

Grafana Labs. (s. f.-c). *Run Grafana Docker image*. https://grafana.com/docs/grafana/latest/setup-grafana/installation/docker/

Docker, Inc. (s. f.-a). *Bridge network driver*. https://docs.docker.com/engine/network/drivers/bridge/

Docker, Inc. (s. f.-b). *Volumes*. https://docs.docker.com/engine/storage/volumes/

[⬅️ Anterior](../Practica9-3/README.md) · [Índice](../README.md) · [Siguiente · Práctica 10.1 ➡️](../../Capitulo10/Practica10-1/README.md)

<!-- {% endraw %} -->
