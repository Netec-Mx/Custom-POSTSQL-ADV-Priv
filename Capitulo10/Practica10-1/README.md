# Práctica 10.1. Versionamiento de Objetos PostgreSQL con Git

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior · Práctica 9.4](../../Capitulo09/Practica9-4/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica10-2/README.md)

## Objetivo de la práctica

Al finalizar la práctica, serás capaz de versionar el contrato de datos de ventas y conectarlo a Power BI Desktop.

## Duración aproximada

60 minutos, con herramientas instaladas.

## Flujo de trabajo

```mermaid
flowchart LR
 A[DW C8] --> B[Vista SQL] --> C[Git commit] --> D[Power BI]
```

## Instrucciones

**Descripción:** Comercial Andina requiere mantener su plataforma de datos y reportes sin afectar los pedidos existentes. Esta práctica continúa el flujo de cambios del capítulo 10.

**Preparación:** completar la [preparación común](../README.md#preparación-común), trabajar desde la raíz de la copia local de `recursos/` y conservar las variables PGHOST, PGPORT, PGDATABASE y PGUSER en la misma terminal PowerShell. Los bloques SQL se ejecutan en psql, conectado a `lab_storage`, o mediante los archivos indicados; no pegar comandos de terminal en DBeaver. Si se abre otra terminal, repetir la configuración común. No continuar después de un error.

### Tarea 1. Inicializar Git

Desde PowerShell, en la copia de recursos:

```powershell
git init -b main
git config user.name "Estudiante Netec"
git config user.email "estudiante@example.invalid"
git status --short
Get-Content .gitignore
```

Se crea un repositorio local; no requiere GitHub. `git status` lista cambios sin confirmar. Revisar la exclusión de secretos antes del primer commit.

### Tarea 2. Crear el contrato de datos

Abrir [01_ventas.sql](../recursos/sql/01_ventas.sql) y [02_control.sql](../recursos/sql/02_control.sql). El primero agrega las ventas por mes; el segundo crea el registro de despliegues, inicialmente vacío. Ejecutar:

```powershell
psql -X -v ON_ERROR_STOP=1 -1 -f sql/01_ventas.sql -f sql/02_control.sql
if ($LASTEXITCODE -ne 0) { throw 'Fallo SQL' }
git add sql/01_ventas.sql sql/02_control.sql sql/00_preflight.sql .gitignore
git commit -m "C10: contrato de ventas y control"
git log --oneline -3
```

`-X` ignora la configuración personal de psql, `ON_ERROR_STOP` detiene la ejecución ante errores y `-1` agrupa los archivos en una transacción. La vista no copia ni modifica los hechos del DW. Si ya existe una vista C10 de la versión corta con tipos diferentes, no eliminarla automáticamente: revisar la definición y acordar una migración de contrato.

### Tarea 3. Demostrar un segundo cambio versionado

```powershell
Add-Content -Encoding UTF8 sql/02_control.sql "`n-- Registro de promociones confirmadas; no almacena intentos fallidos."
git diff -- sql/02_control.sql
git add sql/02_control.sql
git commit -m "Documentar registro de promociones"
git log --oneline -3
```

El segundo commit cambia documentación, no la estructura ni los datos. `git revert` revierte cambios del repositorio, no del servidor.

### Tarea 4. Crear identidad de lectura

Abrir `psql -X -v ON_ERROR_STOP=1`. Ejecutar como administrador, una sola vez:

```sql
CREATE ROLE c10_bi_lector LOGIN;
\password c10_bi_lector
GRANT CONNECT ON DATABASE lab_storage TO c10_bi_lector;
GRANT USAGE ON SCHEMA lab_c10_devops TO c10_bi_lector;
GRANT SELECT ON lab_c10_devops.v_ventas, lab_c10_devops.despliegues TO c10_bi_lector;
```

Si el rol existe, comprobar que pertenece a este laboratorio, no es superusuario y no tiene membresías ni permisos de escritura no previstos. No cambiar contraseñas de terceros. `\password` solicita la clave sin escribirla en el script. Probar con una nueva sesión PowerShell (o salir de psql primero):

```powershell
psql -X -U c10_bi_lector -W -c "SELECT * FROM lab_c10_devops.v_ventas ORDER BY periodo;"
```

### Tarea 5. Conectar Power BI Desktop

1. Abrir un informe en blanco. Inicio → Obtener datos → Más → Base de datos → Base de datos PostgreSQL (no Excel).
2. Servidor `127.0.0.1:55432` (ajustar si cambió el puerto o el nombre necesario para TLS); base `lab_storage`; modo **Importar**.
3. Seleccionar autenticación de base de datos, usuario `c10_bi_lector`, contraseña definida. No usar postgres. Si falla TLS, resolver la confianza del certificado local con el instructor.
4. En Navegador, seleccionar `lab_c10_devops.v_ventas` y pulsar **Transformar datos**.

![Navegador de Power BI](../images/PBI/Capitulo1/img2.png)
*Referencia visual: PBI-BAS, práctica 1, origen Excel. En este laboratorio elegir la vista PostgreSQL indicada.*

5. En Power Query renombrar la consulta a `v_ventas`; tipos: periodo = fecha, ventas = entero, ingresos = decimal fijo (o decimal si la precisión lo requiere). Cerrar y aplicar.
6. En la vista de informe insertar gráfico de columnas agrupadas: periodo (campo fecha sin jerarquía) en eje X, suma de ingresos en eje Y. Guardar como `C10_DevOps.pbix` localmente.

![Panel de campos y visualizaciones](../images/PBI/Capitulo1/img4.png)
*Referencia de la interfaz del curso Power BI; sustituir los campos originales por periodo e ingresos.*

## Resultado esperado

Dos commits locales, vista mensual consultable y un informe con una gráfica de ingresos. En el modelo oficial se cuentan exclusivamente pedidos confirmados; en la variante corta se incluyen todas las ventas de prueba. No fijar cifras: verificar `SELECT SUM(ventas), SUM(ingresos) FROM lab_c10_devops.v_ventas;`.

## Evidencias y comprobación

Guardar de forma privada el `git log`, resultado SQL y captura del informe sin credenciales. Explicar por qué Git no ejecuta migraciones ni modifica el servidor por sí mismo.
