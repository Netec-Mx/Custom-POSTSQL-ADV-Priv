# Práctica 10.2. Automatización de Migraciones con Liquibase

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica10-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica10-3/README.md)

## Objetivo de la práctica

Al finalizar la práctica, serás capaz de aplicar y verificar dos changesets con Liquibase sin repetirlos.

## Duración aproximada

60 minutos, con herramientas instaladas.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Changelog] --> B[Validate] --> C[Update] --> D[Historial]
```

## Instrucciones

**Descripción:** Comercial Andina requiere mantener su plataforma de datos y reportes sin afectar los pedidos existentes. Esta práctica continúa el flujo de cambios del capítulo 10.

**Preparación:** completar la [preparación común](../README.md#preparación-común), trabajar desde la raíz de la copia local de `recursos/` y conservar las variables PGHOST, PGPORT, PGDATABASE y PGUSER en la misma terminal PowerShell. Los bloques SQL se ejecutan en psql, conectado a `lab_storage`, o mediante los archivos indicados; no pegar comandos de terminal en DBeaver. Si se abre otra terminal, repetir la configuración común. No continuar después de un error.

### Tarea 1. Preparar esquema aislado

En psql como administrador:

```sql
CREATE SCHEMA IF NOT EXISTS lab_c10_liquibase;
```

Revisar [changelog.sql](../recursos/liquibase/changelog.sql). Contiene `netec:001` (tabla) y `netec:002` (fila), ambos con rollback explícito. No editar después de ejecutar. No reutilizar el esquema de Flyway.

### Tarea 2. Configurar Liquibase en PowerShell

```powershell
$env:LIQUIBASE_COMMAND_URL = "jdbc:postgresql://$($env:PGHOST):$($env:PGPORT)/lab_storage"
$env:LIQUIBASE_COMMAND_USERNAME = 'postgres'
$env:LIQUIBASE_COMMAND_PASSWORD = [System.Net.NetworkCredential]::new('',(Read-Host 'Contraseña PostgreSQL' -AsSecureString)).Password
$env:LIQUIBASE_COMMAND_CHANGELOG_FILE = 'liquibase/changelog.sql'
$env:LIQUIBASE_COMMAND_DEFAULT_SCHEMA_NAME = 'lab_c10_liquibase'
$env:LIQUIBASE_LIQUIBASE_SCHEMA_NAME = 'lab_c10_liquibase'
```

La contraseña queda temporalmente en el entorno del proceso; no imprimirla. Si se exige verificación TLS, añadir las opciones JDBC y truststore correspondientes al certificado del laboratorio.

### Tarea 3. Validar y ejecutar

```powershell
try {
 foreach ($accion in @('validate','status','update-sql','update','status','update')) {
  liquibase $accion
  if ($LASTEXITCODE -ne 0) { throw "Liquibase fallo en $accion" }
 }
} finally { Remove-Item Env:LIQUIBASE_COMMAND_PASSWORD -ErrorAction SilentlyContinue }
```

`validate` comprueba el changelog; `status` muestra cambios pendientes; `update-sql` previsualiza SQL; `update` aplica cambios. La segunda ejecución no debe insertar otra fila. La previsualización no sustituye las pruebas.

### Tarea 4. Consultar el historial y versionar

En psql:

```sql
SELECT * FROM lab_c10_liquibase.catalogo_estado;
SELECT id,author,exectype,dateexecuted FROM lab_c10_liquibase.databasechangelog ORDER BY orderexecuted;
```

En PowerShell:

```powershell
git add liquibase/changelog.sql
git commit -m "Liquibase: catalogo de estados"
```

## Resultado esperado

En una primera ejecución limpia: una fila OK, dos changesets ejecutados, cero pendientes al repetir update. No se generan registros ficticios en el tablero: el historial real se incorporará en 10.3.

## Evidencias y comprobación

Conservar la salida de `status`, dos filas de historial y segundo update. Explicar que el rollback depende del tipo de cambio y no siempre recupera los datos. No ejecutar rollback en la secuencia principal, pues la práctica siguiente requiere ambos cambios aplicados.
