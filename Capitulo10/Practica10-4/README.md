# Práctica 10.4. Diseño de una Tubería CI/CD para PostgreSQL

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica10-3/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica10-5/README.md)

## Objetivo de la práctica

Al finalizar la práctica, serás capaz de automatizar una entrega SQL y comprobar que un fallo detiene la ejecución y revierte la transacción.

## Duración aproximada

60 minutos, con herramientas instaladas.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Commit] --> B[Release DEV] --> C[Prueba] --> D[Registro confirmado]
```

## Instrucciones

**Descripción:** Comercial Andina requiere mantener su plataforma de datos y reportes sin afectar los pedidos existentes. Esta práctica continúa el flujo de cambios del capítulo 10.

**Preparación:** completar la [preparación común](../README.md#preparación-común), trabajar desde la raíz de la copia local de `recursos/` y conservar las variables PGHOST, PGPORT, PGDATABASE y PGUSER en la misma terminal PowerShell. Los bloques SQL se ejecutan en psql, conectado a `lab_storage`, o mediante los archivos indicados; no pegar comandos de terminal en DBeaver. Si se abre otra terminal, repetir la configuración común. No continuar después de un error.

### Tarea 1. Revisar los archivos de la entrega

Abrir [04_release.sql](../recursos/sql/04_release.sql) y [05_test.sql](../recursos/sql/05_test.sql). El primero valida destino y orden, crea una tabla de versión e inserta 1.0.0. El segundo verifica la versión y registra únicamente una promoción válida. No ejecutarlos separadamente; se requiere la misma transacción.

### Tarea 2. Ejecutar la tubería local en DEV

Desde PowerShell:

```powershell
psql -X -v ON_ERROR_STOP=1 -1 -v destino=lab_c10_dev -v ambiente=DEV `
 -f sql/04_release.sql -f sql/05_test.sql
if ($LASTEXITCODE -ne 0) { throw 'Validacion DEV fallida' }
```

`-v` define variables de psql; `:"destino"` escapa identificadores y `:'ambiente'` valores. El código de salida informa si el proceso fue correcto. Validar en psql:

```sql
SELECT * FROM lab_c10_dev.version_app;
SELECT * FROM lab_c10_devops.despliegues ORDER BY aplicado_en;
```

### Tarea 3. Ejecutar una prueba negativa controlada

Comprobar primero que el esquema negativo no existe:

```powershell
psql -X -v ON_ERROR_STOP=1 -c "SELECT to_regnamespace('lab_c10_ci_negativa') IS NULL AS destino_libre;"
```

Continuar solo si `destino_libre=t`.

```powershell
psql -X -v ON_ERROR_STOP=1 -1 -v destino=lab_c10_ci_negativa -v ambiente=DEV `
 -f sql/04_release.sql -c 'SELECT 1/0;'
if ($LASTEXITCODE -eq 0) { throw 'La prueba negativa debia fallar' }
psql -X -v ON_ERROR_STOP=1 -c "SELECT 1 / (to_regclass('lab_c10_ci_negativa.version_app') IS NULL)::int AS rollback_ok;"
if ($LASTEXITCODE -ne 0) { throw 'Rollback no comprobado' }
```

El error de división es intencional. `rollback_ok=1` demuestra que la tabla negativa no quedó creada; no se registra un éxito falso. La prueba no altera el DEV que ya se confirmó.

### Tarea 4. Integración continua opcional con GitHub Actions

Revisar [ci.yml](https://github.com/Netec-Mx/Custom-POSTSQL-ADV-Priv/blob/main/Capitulo10/recursos/.github/workflows/ci.yml). Usa PostgreSQL 18 desechable, no accede a `lab_storage` del equipo y no requiere cargar el DW. La contraseña del YAML solo pertenece al contenedor efímero de CI. En un repositorio GitHub autorizado, publicar el código y comprobar la pestaña Actions. No publicar datos, capturas sensibles ni archivos PBIX. No hay despliegue remoto automático a PROD. La ruta local ya constituye la prueba de la tubería y no requiere cuenta externa.

```powershell
git add sql/04_release.sql sql/05_test.sql .github/workflows/ci.yml
git commit -m "CI: validar y probar release PostgreSQL"
```

## Resultado esperado

DEV queda registrado con versión 1.0.0; QA y PROD quedan pendientes en una ejecución inicial. La prueba negativa falla y revierte. El workflow opcional debe aprobar únicamente cuando la validación y el rollback esperado se cumplen.

## Evidencias y comprobación

Guardar código de salida, consulta de evidencia y, si se ejecutó, captura del job de CI. Explicar por qué un pipeline verde en una instancia aislada no sustituye las pruebas funcionales con datos reales.
