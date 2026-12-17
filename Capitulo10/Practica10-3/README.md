# Práctica 10.3. Gestión de Migraciones con Flyway

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica10-2/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica10-4/README.md)

## Objetivo de la práctica

Al finalizar la práctica, serás capaz de aplicar migraciones SQL versionadas con Flyway y consolidar ambos historiales en Power BI.

## Duración aproximada

60 minutos, con herramientas instaladas.

## Flujo de trabajo

```mermaid
flowchart LR
 A[V1 y V2] --> B[Migrate] --> C[Validate] --> D[Vista de migraciones] --> E[Power BI]
```

## Instrucciones

**Descripción:** Comercial Andina requiere mantener su plataforma de datos y reportes sin afectar los pedidos existentes. Esta práctica continúa el flujo de cambios del capítulo 10.

**Preparación:** completar la [preparación común](../README.md#preparación-común), trabajar desde la raíz de la copia local de `recursos/` y conservar las variables PGHOST, PGPORT, PGDATABASE y PGUSER en la misma terminal PowerShell. Los bloques SQL se ejecutan en psql, conectado a `lab_storage`, o mediante los archivos indicados; no pegar comandos de terminal en DBeaver. Si se abre otra terminal, repetir la configuración común. No continuar después de un error.

### Tarea 1. Preparar el esquema y revisar los scripts

En psql:

```sql
CREATE SCHEMA IF NOT EXISTS lab_c10_flyway;
```

Abrir [V1](../recursos/flyway/migrations/V1__crear_indicadores.sql), [V2](../recursos/flyway/migrations/V2__cargar_indicadores.sql) y [flyway.conf](../recursos/flyway/flyway.conf). V1 crea una tabla, V2 agrega dos indicadores. La doble barra baja separa versión y descripción. `cleanDisabled=true` evita la limpieza destructiva. Ajustar la URL del archivo si cambió el puerto o se requieren parámetros JDBC de TLS.

### Tarea 2. Ejecutar desde PowerShell

```powershell
$env:FLYWAY_USER = 'postgres'
$env:FLYWAY_PASSWORD = [System.Net.NetworkCredential]::new('',(Read-Host 'Contraseña PostgreSQL' -AsSecureString)).Password
try {
 foreach ($accion in @('info','migrate','validate','info','migrate')) {
  flyway -configFiles=flyway/flyway.conf $accion
  if ($LASTEXITCODE -ne 0) { throw "Flyway fallo en $accion" }
 }
} finally { Remove-Item Env:FLYWAY_PASSWORD -ErrorAction SilentlyContinue }
```

`info` muestra estado, `migrate` aplica pendientes y `validate` compara las migraciones aplicadas con los archivos. No usar repair para ocultar inconsistencias. Si el CLI detecta otra configuración local, comprobar que se selecciona este archivo y el esquema correcto antes de migrar.

### Tarea 3. Comprobar historial y construir la vista BI

En psql:

```sql
SELECT * FROM lab_c10_flyway.indicador;
SELECT version,description,success FROM lab_c10_flyway.flyway_schema_history WHERE version IS NOT NULL ORDER BY installed_rank;
```

En PowerShell:

```powershell
psql -X -v ON_ERROR_STOP=1 -1 -f sql/03_migraciones.sql
if ($LASTEXITCODE -ne 0) { throw 'Fallo vista migraciones' }
git add flyway sql/03_migraciones.sql
git commit -m "Flyway: indicadores e historial consolidado"
```

La [vista](../recursos/sql/03_migraciones.sql) usa UNION ALL para juntar las ejecuciones de las dos herramientas; no intenta unificar sus motores de migración. Validar en psql:

```sql
SELECT herramienta,estado,count(*) AS migraciones
FROM lab_c10_devops.v_migraciones GROUP BY 1,2 ORDER BY 1,2;
```

### Tarea 4. Agregar una gráfica a Power BI

Abrir `C10_DevOps.pbix`. Obtener datos → PostgreSQL → mismo servidor, base y lector → seleccionar `v_migraciones`. Renombrar consulta a `v_migraciones`. En una página nueva llamada **Control DevOps**, insertar gráfico de columnas: herramienta en eje X, recuento de version en eje Y, estado en leyenda. No crear relaciones con `v_ventas`. Guardar.

## Resultado esperado

Dos indicadores Flyway, dos versiones exitosas y cuatro migraciones OK en total (2 por herramienta) si el laboratorio es nuevo. Si existen migraciones previas, los valores reales prevalecen. El recuento refleja registros actuales del historial, no el total histórico de intentos o rollbacks.

## Evidencias y comprobación

Captura de `info`, consulta de ambos historiales y gráfico por herramienta. Identificar dónde se almacenan los checksums y por qué no se deben cambiar archivos ya aplicados.
