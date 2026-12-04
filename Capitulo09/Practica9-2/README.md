# Práctica 9.2. Diagnóstico de Problemas mediante Logs PostgreSQL

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica9-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica9-3/README.md)

## Objetivo

Localizar los registros reales del clúster, generar eventos controlados, correlacionar errores y latencias y preparar una captura reproducible para pgBadger sin desactivar pgAudit ni modificar datos comerciales.

Duración sugerida: 60–75 minutos.

## Caso empresarial y fundamentos

Las vistas de 9.1 permiten observar el presente; los logs conservan eventos históricos según su configuración. Comercial Andina requiere identificar qué ocurrió, cuándo, en qué sesión y con qué impacto. No todo error requiere cambiar parámetros: primero delimitar el incidente y verificar la causa.

| Concepto | Aplicación |
|---|---|
| SQLSTATE | Código estable de cinco caracteres, por ejemplo 22012 (división por cero). |
| Severidad | DEBUG, INFO, NOTICE, WARNING, LOG, ERROR, FATAL y PANIC; el orden de LOG depende del destino. |
| Prefijo | Fecha, PID, usuario, base y otros campos que permiten correlacionar eventos. |
| `logging_collector` | Captura stderr y permite archivos CSV/JSON; requiere reinicio para cambiarlo. |
| `log_min_duration_statement` | Umbral en ms; 0 registra todas las duraciones, -1 desactiva este mecanismo. |
| Rotación | Cambia archivo activo; no equivale a retención ni eliminación automática. |
| pgAudit | Auditoría de C7; complementa el diagnóstico, no sustituye los logs del motor. |
| Ventana | Intervalo de análisis con origen, zona horaria, formato y cobertura documentados. |

```mermaid
flowchart LR
 A[Evento PostgreSQL] --> B[Destino y prefijo]
 B --> C[Archivo real]
 C --> D[Captura privada]
 D --> E[Correlación SQLSTATE y PID]
 E --> F[9.3 pgBadger]
```

## Preparación común

**PowerShell:**

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

**Bash:**

```bash
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

**SQL:**

```sql
SELECT current_database(),current_setting('server_version'),pg_is_in_recovery();
SELECT to_regclass('lab_c9_monitoreo.prueba_lock');
SELECT * FROM lab_c9_monitoreo.v_frescura;
SHOW shared_preload_libraries;
SHOW pgaudit.log;
```

No continuar si falta 9.1. Trabajar con una sesión local autorizada. Los logs pueden incluir SQL, datos personales y parámetros; no copiar archivos completos a Git ni ampliar permisos de PGDATA.

## Tarea 1. Inventariar configuración y destino

```sql
SELECT name,setting,unit,context,source,sourcefile,pending_restart FROM pg_settings
WHERE name IN ('log_destination','logging_collector','log_directory','log_filename',
 'log_line_prefix','log_timezone','log_min_messages','log_min_error_statement',
 'log_error_verbosity','log_min_duration_statement','log_statement','log_duration',
 'log_lock_waits','deadlock_timeout','log_rotation_age','log_rotation_size','log_truncate_on_rotation')
ORDER BY name;
SELECT pg_current_logfile('stderr') AS stderr,pg_current_logfile('csvlog') AS csv,
 pg_current_logfile('jsonlog') AS json;
SELECT sourcefile,sourceline,name,error FROM pg_file_settings WHERE error IS NOT NULL;
```

La ruta devuelta por `pg_current_logfile()` es relativa a PGDATA si no es absoluta. Con collector apagado devuelve NULL; Debian normalmente captura stderr en el archivo del clúster mostrado por `pg_lsclusters`. Si se usa syslog/journald u otro mecanismo, no asumir que ese archivo contiene eventos. Esta práctica utiliza stderr y el prefijo Debian habitual `%m [%p] %q%u@%d `; se puede usar CSV si ya está habilitado, pero no mezclar formatos de una misma ventana. No se exige reiniciar el clúster para el flujo principal.

### Configuración opcional si el destino actual no permite capturar stderr

El flujo normal no requiere cambios globales. Solo si el instructor confirma que no existe un destino utilizable, realizar este procedimiento **antes de iniciar la ventana de captura**. Guardar los valores originales y comprobar `sourcefile` y `pending_restart`; si una configuración proviene de `postgresql.auto.conf` o de un include que prevalece, editar la fuente aprobada en lugar de crear una sobreescritura inadvertida.

```bash
# Bash root; respaldo privado de configuración y valores vigentes.
q() { runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -v ON_ERROR_STOP=1 -c "$1"; }
CONF=$(q 'SHOW config_file;')
CFG_BACKUP=$(mktemp -d /root/c9-logs-conf-XXXXXX)
cp -p "$CONF" "$CFG_BACKUP/postgresql.conf"
q "SELECT name,setting,sourcefile FROM pg_settings WHERE name IN ('logging_collector','log_destination','log_line_prefix');" > "$CFG_BACKUP/valores.txt"
# Solo si falta stderr: conservar destinos existentes y agregarlo.
DEST=$(q 'SHOW log_destination;')
if ! printf '%s' "$DEST" | tr ',' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | grep -qx stderr; then
  pg_conftool 18 main set log_destination "$DEST,stderr"
fi
# Solo si el collector está apagado y se necesita un archivo gestionado por PostgreSQL.
if [ "$(q 'SHOW logging_collector;')" = off ]; then
  pg_conftool 18 main set logging_collector on
fi
# Si el prefijo anterior no es compatible, ajustar con autorización.
# pg_conftool 18 main set log_line_prefix '%m [%p] %q%u@%d '
q 'SELECT sourcefile,sourceline,name,error FROM pg_file_settings WHERE error IS NOT NULL;'
printf 'Respaldo: %s\n' "$CFG_BACKUP"
```

Si hay errores, restaurar antes de aplicar. Si se cambió `logging_collector`, coordinar `pg_ctlcluster 18 main restart`; si solo se cambió destino/prefijo, `pg_ctlcluster 18 main reload`. Verificar `pg_lsclusters`, `SHOW logging_collector`, `SHOW log_destination`, `SHOW log_line_prefix`, `SHOW shared_preload_libraries` y `SHOW ssl`. Si los valores no coinciden, revisar precedencia. Volver a Tarea 2 y crear una captura nueva. Tras completar 9.3, restaurar únicamente los parámetros modificados según `valores.txt` y recargar/reiniciar según corresponda. El respaldo completo solo se restaura si no hubo otros cambios posteriores. No borrar archivos de logs ni desactivar pgAudit.

## Tarea 2. Preparar captura acotada en Linux

Salir de psql con `\q`. Mantener esta terminal Bash abierta para conservar variables. Los comandos siguientes no cambian configuración. Si el prefijo actual es compatible con pgBadger (fecha y PID, formato reconocido), conservarlo. Si no lo es, consultar `pgbadger --help` en 9.3; con autorización se puede ajustar `log_line_prefix` temporalmente mediante `pg_conftool 18 main set log_line_prefix '%m [%p] %q%u@%d '` y recargar. Antes de editar, respaldar el archivo de configuración y revisar `sourcefile` (una sobreescritura en auto.conf puede prevalecer). Restaurar el valor anterior después de la captura. No cambiar `log_destination` ni `logging_collector` solo por comodidad.

```bash
# Función auxiliar en esta terminal; todas las consultas son de solo lectura.
q() { runuser -u postgres -- psql -X -At -p 5432 -d lab_storage -v ON_ERROR_STOP=1 -c "$1"; }
DATA=$(q 'SHOW data_directory;')
COLLECTOR=$(q 'SHOW logging_collector;')
DEST=$(q 'SHOW log_destination;')
PREFIJO=$(q 'SHOW log_line_prefix;')
printf 'collector=%s destino=%s prefijo=<%s>\n' "$COLLECTOR" "$DEST" "$PREFIJO"
# Resolver el archivo stderr real; no confundir con un log de réplica.
if [ "$COLLECTOR" = on ]; then
  LOG=$(q "SELECT pg_current_logfile('stderr');")
  if [ -n "$LOG" ] && [[ "$LOG" != /* ]]; then LOG="$DATA/$LOG"; fi
else
  LOG=$(pg_lsclusters -h | awk '$1==18 && $2=="main" {print $NF}')
fi
printf 'Archivo candidato: %s\n' "$LOG"
ls -l -- "$LOG"
tail -n 5 -- "$LOG"
```

**Punto de control:** continuar únicamente si `LOG` existe, es legible y contiene stderr de 18/main. Si no, usar la alternativa CSV de abajo o pedir al instructor localizar el destino real. Si el clúster no genera ningún archivo compatible, con autorización habilitar `logging_collector` y un destino stderr preservando los otros destinos, respaldar configuración, comprobar `pg_file_settings`, coordinar reinicio con `pg_ctlcluster 18 main restart` y verificar pgAudit/PGSS/TLS. No ejecutar ese cambio si no es necesario.

```bash
# Crear evidencia privada fuera del repositorio. mktemp evita sobrescribir capturas anteriores.
umask 077
install -d -m 700 /root/c9-evidencias
CAP=$(mktemp -d /root/c9-evidencias/ventana-XXXXXX)
# Guardar dispositivo/inodo y tamaño para detectar rotación o truncado.
INODO=$(stat -c '%d:%i' -- "$LOG")
INICIO=$(stat -c '%s' -- "$LOG")
printf '%s' "$PREFIJO" > "$CAP/prefijo.txt"
printf '%s\n' "$LOG" > "$CAP/origen.txt"
date -Is > "$CAP/inicio.txt"
q 'SHOW log_timezone;' > "$CAP/zona-log.txt"
printf 'Captura: %s; offset inicial: %s\n' "$CAP" "$INICIO"
```

No rotar durante la ventana. El archivo puede crecer por otras sesiones; elegir un momento de laboratorio sin carga sensible. Si se rota, no concatenar ciegamente; repetir en una nueva ventana. Con collector activo, `SELECT pg_rotate_logfile();` solicita rotación, no garantiza nombre nuevo; comprobar ruta y no usarlo en mitad de esta captura.

## Tarea 3. Generar eventos de prueba sin cambiar datos C8

En la misma terminal Bash ejecutar una sesión psql independiente. Los errores son intencionales y `ON_ERROR_STOP=0` permite continuar. Los ajustes son de sesión y desaparecen al salir. No se cambia pgAudit.

```bash
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=0 <<'SQL'
SET application_name='c9_prueba_logs';
SET log_min_messages='warning';
SET log_min_error_statement='error';
SET log_error_verbosity='verbose';
SET log_min_duration_statement=0; -- Solo esta conexión didáctica.
SELECT pg_backend_pid() AS pid_prueba,clock_timestamp() AS hora_prueba;
-- Marca identificable en el log, sin datos sensibles.
DO $$ BEGIN RAISE LOG 'C9_INICIO_CAPTURA'; END $$;
-- Latencia conocida por espera artificial; no representa coste real de CPU.
SELECT pg_sleep(0.25) /* C9_LATENCIA */;
SELECT pg_sleep(0.50) /* C9_LATENCIA */;
SELECT pg_sleep(1.10) /* C9_LATENCIA */;
-- Consulta real del DW, devuelve solo agregados.
SELECT count(*),sum(importe) FROM lab_c8_dw.mv_kpi_mensual;
-- Error 22012: división por cero; autocommit permite continuar.
SELECT 1/0 /* C9_ERROR_22012 */;
-- Error 23505: clave duplicada en tabla temporal, no en pedidos.
CREATE TEMP TABLE c9_error_pk(id int PRIMARY KEY);
INSERT INTO c9_error_pk VALUES (1);
INSERT INTO c9_error_pk VALUES (1) /* C9_ERROR_23505 */;
-- Error 57014: cancelación por statement_timeout, solo esta sesión.
SET statement_timeout='300ms';
SELECT pg_sleep(2) /* C9_ERROR_57014 */;
RESET statement_timeout;
DO $$ BEGIN RAISE WARNING 'C9_ADVERTENCIA_CONTROLADA'; END $$;
DO $$ BEGIN RAISE LOG 'C9_FIN_CAPTURA'; END $$;
SQL
```

Esperar errores controlados y finalización de psql. La tabla temporal se elimina al cerrar la sesión. No ejecutar dentro de una transacción única; tras el primer error quedaría abortada.

### Evento de espera por bloqueo (opcional recomendado)

Repetir las tres conexiones de 9.1. En A ejecutar `BEGIN; UPDATE lab_c9_monitoreo.prueba_lock SET valor=valor+1 WHERE id=1;`. En B ejecutar los ajustes y el UPDATE siguientes. Mantener A abierta unos segundos, observar desde C y revertir ambas transacciones. No usar tablas del DW.

```sql
SET application_name='c9_log_lock';
SET log_lock_waits=on;
SET deadlock_timeout='200ms';
SET log_error_verbosity='verbose';
SET log_min_error_statement='error';
BEGIN;
SET LOCAL lock_timeout='5s';
UPDATE lab_c9_monitoreo.prueba_lock SET valor=valor+2 WHERE id=1;
-- Si vence el timeout: SQLSTATE 55P03; ejecutar ROLLBACK.
ROLLBACK;
```

El log puede incluir mensajes de espera y cancelación. No confundir lock_timeout con deadlock (40P01). A también debe ejecutar ROLLBACK. Verificar valor inicial intacto y cerrar conexiones de prueba.

## Tarea 4. Extraer la ventana y correlacionar eventos

En la terminal original que conserva `CAP`, `LOG`, `INODO` e `INICIO`:

```bash
sleep 2 # Dar tiempo al colector o redirección de stderr.
FIN=$(stat -c '%s' -- "$LOG")
if [ "$(stat -c '%d:%i' -- "$LOG")" = "$INODO" ] && [ "$FIN" -ge "$INICIO" ]; then
  # Copiar exactamente el intervalo de bytes observado, no todo el histórico.
  dd if="$LOG" of="$CAP/ventana.log" iflag=skip_bytes,count_bytes \
    skip="$INICIO" count="$((FIN-INICIO))" status=none
  date -Is > "$CAP/fin.txt"
  test -s "$CAP/ventana.log" && wc -l "$CAP/ventana.log"
  grep -nE 'C9_|22012|23505|57014|55P03|duration:' "$CAP/ventana.log" | tail -n 35
else
  echo 'Rotación/truncado detectado: repetir la ventana; no usar captura incompleta.'
fi
```

Si el collector está activo, volver a consultar `pg_current_logfile('stderr')` y comprobar que la ruta sigue siendo la misma; si cambió, repetir aunque el archivo anterior exista. Si el sistema rota por copia/truncado, la comparación de tamaño/inodo no detecta todos los casos; comprobar marcas de inicio/fin y coherencia temporal. No publicar el contenido del grep si contiene datos de terceros.

| Evento | SQLSTATE esperado | Interpretación |
|---|---|---|
| División por cero | 22012 | Validar denominador o regla de negocio. |
| PK duplicada | 23505 | Revisar clave y estrategia de inserción. |
| Cancelación por timeout | 57014 | Investigar duración y límite configurado. |
| Timeout de lock (opcional) | 55P03 | Identificar bloqueador y duración. |
| RAISE WARNING | 01000 habitualmente | Advertencia explícita de laboratorio. |

Correlacionar PID, hora, severidad, SQLSTATE y sentencia. El PID puede reutilizarse; combinarlo con fecha/sesión. No asumir que una advertencia es un fallo. El log de duración puede contener entradas de pgAudit adicionales, no sumar ambas como si fueran ejecuciones independientes.

## Tarea 5. Verificar conservación y preparar 9.3

```bash
# Guardar puntero a la captura elegida para la siguiente práctica.
if test -s "$CAP/ventana.log" && grep -q 'C9_INICIO_CAPTURA' "$CAP/ventana.log" \
  && grep -q 'C9_FIN_CAPTURA' "$CAP/ventana.log"; then
  printf '%s\n' "$CAP" > /root/c9-evidencias/captura-actual.txt
  chmod 600 /root/c9-evidencias/captura-actual.txt
  ls -lh "$CAP"
else
  echo 'Captura incompleta: revisar destino, severidad y rotación antes de 9.3.'
fi
runuser -u postgres -- psql -X -p 5432 -d lab_storage -c 'SHOW shared_preload_libraries;'
runuser -u postgres -- psql -X -p 5432 -d lab_storage -c 'SHOW ssl;'
runuser -u postgres -- psql -X -p 5432 -d lab_storage -c 'SELECT * FROM lab_c9_monitoreo.v_frescura;'
```

**Alternativa CSV:** si solo existe csvlog, usar `pg_current_logfile('csvlog')`, resolver ruta, elegir un archivo cerrado o capturar una ventana con el mismo procedimiento de offsets en un periodo sin rotación, guardar como `ventana.csv` y comprobar marcas. El CSV puede contener campos multilínea; no usar grep como parser de registros ni cortar a mitad de un registro. Guardar `captura-actual.txt` apuntando al directorio y usar `-f csv` en 9.3. No mezclar stderr y CSV del mismo intervalo. Si no puede garantizar registros completos, utilizar un archivo cerrado aprobado.

## Resultado esperado y evidencias

- Configuración y destino reales documentados, sin reinicios innecesarios.
- Captura privada con fecha, prefijo, origen, ventana y marcas de prueba.
- Errores 22012, 23505 y 57014 identificados; espera opcional correlacionada.
- pgAudit, TLS, PGSS y datos C8 conservados.
- Captura lista para pgBadger; no se sube al repositorio.

**Reto:** elaborar una ficha de incidente con síntoma, alcance, línea temporal, hipótesis, evidencia, acción y verificación. Explicar por qué un error 57014 no justifica aumentar automáticamente statement_timeout.

**Diagnóstico:** archivo vacío: revisar destino, collector, permisos y umbrales; error no visible: revisar `log_min_messages` y `log_min_error_statement`; ruta distinta: repetir ventana; configuración no aplicada: revisar `pg_settings.sourcefile` y `pg_file_settings`. Si se cambió un parámetro global, restaurar únicamente ese cambio con el respaldo y comprobar el valor efectivo. No sobrescribir configuraciones de otros capítulos.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Error reporting and logging*. https://www.postgresql.org/docs/18/runtime-config-logging.html

PostgreSQL Global Development Group. (s. f.-b). *PostgreSQL error codes*. https://www.postgresql.org/docs/18/errcodes-appendix.html

PostgreSQL Global Development Group. (s. f.-c). *System administration functions*. https://www.postgresql.org/docs/18/functions-admin.html

PostgreSQL Global Development Group. (s. f.-d). *Client connection defaults*. https://www.postgresql.org/docs/18/runtime-config-client.html

[⬅️ Anterior](../Practica9-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica9-3/README.md)
