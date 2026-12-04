# Práctica 9.3. Generación de Reportes con pgBadger

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica9-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica9-4/README.md)

## Objetivo

Instalar pgBadger, procesar la captura real de 9.2, visualizar un reporte HTML y relacionar sus métricas con las estadísticas y la frescura del DW, considerando la cobertura y limitaciones del log.

Duración sugerida: 60–75 minutos.

## Caso empresarial y fundamentos

Comercial Andina necesita una revisión periódica de consultas lentas, errores y actividad. pgBadger es un analizador externo de logs, no una extensión SQL ni un agente que deba conectarse a PostgreSQL. Su resultado depende del formato, volumen y política de registro. Un HTML puede contener texto SQL y datos sensibles: tratarlo como evidencia privada.

| Concepto | Aplicación |
|---|---|
| Parser | Interpreta el formato y extrae eventos reconocidos. |
| Ventana | Archivo o intervalo de tiempo analizado, no toda la vida del clúster. |
| Consultas lentas | Sentencias registradas con duración; cobertura depende del umbral. |
| Frecuencia | Ejecuciones registradas de una consulta normalizada por el analizador. |
| Tiempo acumulado | Suma de duraciones registradas; distinto de tiempo de CPU. |
| HTML | Reporte navegable con gráficos y tablas; no requiere publicar un servidor web. |
| Sesgo de captura | Ausencia de logs de consultas rápidas o conexiones limita las conclusiones. |
| Correlación | Comparación con PGSS y métricas del motor para investigar, no igualar cifras sin alinear ventanas. |

```mermaid
flowchart LR
 A[9.2 captura stderr o CSV] --> B[pgBadger]
 B --> C[Reporte HTML privado]
 C --> D[Consultas y errores]
 D --> E[Hipótesis y EXPLAIN]
 E --> F[9.4 Dashboard continuo]
```

## Tarea 1. Instalar herramientas en Debian 13

**PowerShell:**

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

**Bash (root, contenedor):**

```bash
# Identificar sistema, espacio y clúster. No instalar otro PostgreSQL.
cat /etc/os-release
pg_lsclusters
df -h / /var/lib/postgresql
# Actualizar índice de paquetes; no ejecutar dist-upgrade.
apt-get update
apt-cache policy pgbadger sysstat curl
# Instalar únicamente paquetes autorizados; apt conserva los ya instalados.
apt-get install -y pgbadger sysstat curl
pgbadger --version
pgbadger --help | head -n 60
iostat -V
curl --version | head -n 1
```

Esperar versión de pgBadger y ayuda con opciones `-f`, `-p`, `-o`. Si apt no tiene candidato, revisar repositorios Debian aprobados y conectividad; no descargar binarios de sitios desconocidos. No se requiere reinicio de PostgreSQL. Los paquetes instalados en la capa del contenedor pueden perderse si se recrea; repetir instalación si corresponde. No modificar Dockerfile ni Compose.

## Tarea 2. Recuperar y validar la captura de 9.2

```bash
umask 077
CAP=$(cat /root/c9-evidencias/captura-actual.txt)
printf 'Captura seleccionada: %s\n' "$CAP"
ls -lh "$CAP"
cat "$CAP/inicio.txt" "$CAP/fin.txt" "$CAP/zona-log.txt"
# Preservar espacios finales del prefijo, importantes para el parser.
PREFIJO=$(cat "$CAP/prefijo.txt")
printf 'Prefijo=<%s>\n' "$PREFIJO"
if test -s "$CAP/ventana.log"; then
  FORMATO=stderr
  ENTRADA="$CAP/ventana.log"
elif test -s "$CAP/ventana.csv"; then
  FORMATO=csv
  ENTRADA="$CAP/ventana.csv"
else
  echo 'No hay captura válida: volver a 9.2.'
fi
printf 'Formato: %s; archivo: %s\n' "$FORMATO" "$ENTRADA"
sha256sum "$ENTRADA"
```

Continuar solo si el archivo es legible y corresponde a la ventana de prueba. Para stderr, el prefijo debe incluir fecha y PID en un formato soportado; usar exactamente el registrado en 9.2. No cambiar el prefijo de un archivo ya generado. Para CSV, no pasar `-p`. Si el archivo es incompleto o no contiene eventos, volver a 9.2.

## Tarea 3. Generar reporte HTML y comprobar resultado

```bash
# Crear salida nueva, privada, sin sobrescribir el reporte previo.
SALIDA=$(mktemp -d /root/c9-evidencias/reporte-XXXXXX)
if [ "$FORMATO" = stderr ]; then
  pgbadger -f stderr -p "$PREFIJO" -o "$SALIDA/salud.html" "$ENTRADA"
else
  pgbadger -f csv -o "$SALIDA/salud.html" "$ENTRADA"
fi
RC=$?
printf 'Código de salida: %s\n' "$RC"
# Verificar archivo, no asumir éxito solo porque se creó.
if [ "$RC" -eq 0 ] && test -s "$SALIDA/salud.html"; then
  ls -lh "$SALIDA/salud.html"
  pgbadger --version > "$SALIDA/version.txt"
  sha256sum "$ENTRADA" > "$SALIDA/origen.sha256"
  printf '%s\n' "$CAP" > "$SALIDA/captura.txt"
  printf '%s\n' "$SALIDA" > /root/c9-evidencias/reporte-actual.txt
else
  echo 'Fallo de análisis: revisar formato, prefijo y mensajes de pgBadger.'
fi
```

El código 0 y HTML no vacío son condiciones necesarias, no suficientes: abrir el reporte y comprobar que contiene eventos reconocidos. No confundir `-f` (formato de entrada) con formato de salida; la extensión `.html` indica el reporte HTML. No combinar dos destinos del mismo periodo. No ejecutar `--incremental` en esta primera prueba; el modo incremental exige directorio de estado y política de rotación específicos.

## Tarea 4. Visualizar el reporte en Windows

Salir del contenedor o abrir otra terminal PowerShell. No abrir puertos web ni usar `/var/www/html` para una evidencia privada.

```powershell
# Carpeta local fuera del repositorio, protegida por el perfil de usuario.
$Evidence = Join-Path $env:LOCALAPPDATA 'Netec-C9-Evidencias'
New-Item -ItemType Directory -Force -Path $Evidence | Out-Null
$ReportDir = (docker exec -u root postgres-ca-debian13-lab cat /root/c9-evidencias/reporte-actual.txt).Trim()
# Copiar únicamente el HTML generado, no claves ni logs crudos.
docker cp "postgres-ca-debian13-lab:${ReportDir}/salud.html" (Join-Path $Evidence 'salud.html')
Get-Item (Join-Path $Evidence 'salud.html') | Select-Object Name,Length,LastWriteTime
Start-Process (Join-Path $Evidence 'salud.html')
```

El navegador debe mostrar el reporte pgBadger con secciones de actividad y errores disponibles según la captura y versión. Si no abre, verificar ruta, tamaño y permisos. No compartir el HTML sin revisión; puede incluir SQL y usuarios. No cargarlo en servicios públicos.

### Guía visual de verificación (esquema ilustrativo, no captura real)

```text
+------------------------------------------------------------+
| pgBadger · reporte de la ventana de laboratorio            |
+------------------------------------------------------------+
| Overview / Summary: intervalo y actividad reconocida       |
| Queries: duración, frecuencia, consultas más costosas      |
| Events / Errors: errores y advertencias registrados        |
| Locks: esperas registradas, si el evento fue capturado      |
+------------------------------------------------------------+
```

Los nombres de pestañas pueden variar. Buscar las consultas `pg_sleep`, errores de división por cero y clave duplicada; si no aparecen, revisar cobertura y mensajes del parser. La espera artificial de 1,1 s no representa una consulta empresarial costosa. Las secciones de conexiones, checkpoints o autovacuum pueden estar vacías si no se registraron esos eventos.

## Tarea 5. Interpretar y correlacionar con el motor

**Bash:**

```bash
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

**SQL:**

```sql
-- PGSS conserva estadísticas acumuladas, no necesariamente la ventana del HTML.
SELECT dealloc,stats_reset FROM public.pg_stat_statements_info;
SELECT queryid,calls,round(total_exec_time::numeric,2) AS total_ms,
 round(mean_exec_time::numeric,2) AS media_ms,stats_since
FROM public.pg_stat_statements
WHERE dbid=(SELECT oid FROM pg_database WHERE datname=current_database())
 AND (query LIKE '%pg_sleep%' OR query LIKE '%lab_c8_dw.%')
ORDER BY total_exec_time DESC LIMIT 15;
SELECT * FROM lab_c9_monitoreo.v_frescura;
-- Medir un reporte real de lectura, no la espera artificial.
EXPLAIN (ANALYZE,BUFFERS) SELECT * FROM lab_c8_dw.mv_kpi_mensual ORDER BY region,mes;
```

Si PGSS se instaló en otro esquema, adaptar `public.` según 8.3. Las consultas fallidas pueden no quedar contabilizadas en PGSS como ejecuciones exitosas. No esperar igualdad entre `calls` y conteos pgBadger: ventanas, normalización y umbrales son distintos. Para una comparación rigurosa, capturar deltas PGSS antes/después con misma identidad, queryid, stats_since y reset, como en 8.3; no reiniciar contadores globales.

| Hallazgo | Evidencia | Acción propuesta |
|---|---|---|
| Latencia artificial | pg_sleep registrado | Confirmar funcionamiento del parser; no crear índices. |
| Error 22012 | Log y reporte | Validar denominador y manejo de error. |
| Error 23505 | Log y reporte | Revisar clave o idempotencia. |
| Espera por lock | Mensajes y 9.1 | Revisar transacción bloqueadora; no matar sesiones ajenas. |
| Consulta DW costosa | PGSS y EXPLAIN | Comparar con materialización y condiciones de carga. |
| Lote no publicado | v_frescura | Revisar ETL y publicación; no confundir con disponibilidad. |

### Reto de análisis comparativo

Repetir 9.2 en una nueva ventana con `log_min_duration_statement=500` solo en la sesión de prueba, manteniendo las mismas tres esperas artificiales. Generar un segundo HTML con el nuevo directorio de salida. Comparar qué duraciones se registran y explicar por qué no se puede inferir QPS total desde un log con umbral. No modificar la política global de logging.

## Resultado esperado y evidencias

- pgBadger instalado y versión documentada.
- Reporte HTML generado desde la captura real de 9.2, con origen y checksum.
- Visualización local verificada y eventos interpretados.
- Correlación crítica con PGSS, planes y frescura del DW.
- Evidencias privadas, sin publicación de SQL sensible.

**Diagnóstico:** HTML vacío: comprobar prefijo, formato y eventos de duración; `permission denied`: usar copia autorizada, no chmod recursivo; consumo elevado: reducir ventana y consultar opciones de paralelismo soportadas; reportes diferentes: alinear intervalo y política de registro. Si se recrea el contenedor, recuperar solo evidencias autorizadas y reinstalar paquetes. No borrar los logs originales.

## Referencias bibliográficas (APA 7)

Darold, G. (s. f.). *pgBadger: PostgreSQL log analyzer*. https://pgbadger.darold.net/

Darold, G. (s. f.). *pgBadger source code and documentation*. GitHub. https://github.com/darold/pgbadger

Debian Project. (s. f.). *Package: pgbadger (trixie)*. https://packages.debian.org/trixie/pgbadger

PostgreSQL Global Development Group. (s. f.). *pg_stat_statements*. https://www.postgresql.org/docs/18/pgstatstatements.html

[⬅️ Anterior](../Practica9-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica9-4/README.md)
