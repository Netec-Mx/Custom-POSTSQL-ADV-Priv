# Práctica 10.5. Simulación de Despliegue Controlado entre DEV, QA y PROD

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica10-4/README.md) · [Índice](../README.md) · [Siguiente ➡️](../README.md)

## Objetivo de la práctica

Al finalizar la práctica, serás capaz de promover la versión de forma controlada y construir dos páginas de informe en Power BI Desktop.

## Duración aproximada

60 minutos, con herramientas instaladas.

## Flujo de trabajo

```mermaid
flowchart LR
 A[DEV confirmado] --> B[QA] --> C[Aprobación y respaldo] --> D[PROD simulado] --> E[Validación BI]
```

## Instrucciones

**Descripción:** Comercial Andina requiere mantener su plataforma de datos y reportes sin afectar los pedidos existentes. Esta práctica continúa el flujo de cambios del capítulo 10.

**Preparación:** completar la [preparación común](../README.md#preparación-común), trabajar desde la raíz de la copia local de `recursos/` y conservar las variables PGHOST, PGPORT, PGDATABASE y PGUSER en la misma terminal PowerShell. Los bloques SQL se ejecutan en psql, conectado a `lab_storage`, o mediante los archivos indicados; no pegar comandos de terminal en DBeaver. Si se abre otra terminal, repetir la configuración común. No continuar después de un error.

### Tarea 1. Promover a QA y revisar

El archivo [deploy.ps1](../recursos/deploy.ps1) restringe los destinos y exige aprobación explícita para PROD. Ejecutar desde la raíz del laboratorio:

```powershell
.\deploy.ps1 -Ambiente QA
```

Si PowerShell bloquea scripts, consultar la política de la organización; se puede ejecutar el equivalente manual con psql que se muestra en 10.4 cambiando destino a `lab_c10_qa` y ambiente a `QA`. No deshabilitar la política global. Verificar en psql:

```sql
SELECT * FROM lab_c10_qa.version_app;
SELECT * FROM lab_c10_devops.despliegues ORDER BY aplicado_en;
```

### Tarea 2. Preparar respaldo y aprobar PROD simulado

En PowerShell:

```powershell
New-Item -ItemType Directory -Force evidencias | Out-Null
$archivo = "evidencias/c10_preprod_$(Get-Date -Format yyyyMMdd_HHmmss).dump"
pg_dump -Fc -n lab_c10_devops -n lab_c10_dev -n lab_c10_qa -f $archivo
if ($LASTEXITCODE -ne 0) { throw 'Respaldo fallido' }
pg_restore -l $archivo
if ($LASTEXITCODE -ne 0) { throw 'Archivo de respaldo no legible' }
.\deploy.ps1 -Ambiente PROD
```

Si PROD ya existía antes de la práctica, incluir también `-n lab_c10_prod` en el respaldo. El archivo es una copia parcial de los esquemas de entrega, no un respaldo completo del DW ni del clúster. Guardarlo en ubicación privada. Listar el catálogo del dump no garantiza una restauración real; en producción se exige restauración ensayada y plan de recuperación. En la simulación, escribir `APROBAR` solo después de comprobar QA y el archivo. Si falla el script, no registrar éxitos manualmente.

### Tarea 3. Verificar la promoción e integrar C9

En psql:

```sql
SELECT ambiente,version,aplicado_en FROM lab_c10_devops.despliegues WHERE version='1.0.0' ORDER BY aplicado_en;
SELECT * FROM lab_c10_dev.version_app;
SELECT * FROM lab_c10_qa.version_app;
SELECT * FROM lab_c10_prod.version_app;
```

En PowerShell (opcional):

```powershell
psql -X -v ON_ERROR_STOP=1 -1 -f sql/06_monitor.sql
if ($LASTEXITCODE -ne 0) { throw 'Revisar vistas C8/C9' }
git add deploy.ps1 sql/06_monitor.sql
git commit -m "Promocion controlada y vistas de observabilidad"
```

El script opcional expone `v_frescura` del DW oficial y `v_monitor` solo cuando existe la vista corta de C9 con los campos necesarios. Si no existen, omitir estos paneles, no inventar datos ni instalar otra infraestructura.

### Tarea 4. Completar el modelo de Power BI

1. Abrir `C10_DevOps.pbix`. Importar `despliegues` y, si existen, `v_frescura` y `v_monitor` desde el esquema `lab_c10_devops` usando el mismo lector. Renombrar consultas con los nombres exactos de las tablas/vistas. Conservar `v_ventas` y `v_migraciones` anteriores.
2. Power Query: fechas como Fecha o Fecha/hora (en `aplicado_en` y `publicado_en`, conservar zona horaria o documentar conversión), cantidades como entero, ingresos como decimal, estado/ambiente/versión como texto. Cerrar y aplicar. En la vista Modelo no relacionar hechos de distinta granularidad; eliminar relaciones automáticas incorrectas.
3. En Modelado → Nueva medida, crear **cada una por separado** (si el locale pide punto y coma, sustituir comas de separación por `;`).

   ```dax
   Ingresos totales = SUM(v_ventas[ingresos])
   Ventas registradas = SUM(v_ventas[ventas])
   Ticket promedio = DIVIDE([Ingresos totales], [Ventas registradas], 0)
   Migraciones OK = COALESCE(CALCULATE(COUNTROWS(v_migraciones), v_migraciones[estado] = "OK"), 0)
   Ambientes liberados = COALESCE(CALCULATE(DISTINCTCOUNT(despliegues[ambiente]), despliegues[version] = "1.0.0"), 0)
   Avance v1 = DIVIDE([Ambientes liberados], 3, 0)
   ```

Dar formato de porcentaje a `Avance v1`, moneda o decimal a ingresos según los datos del curso; no asumir una moneda si no está definida.

### Tarea 5. Construir las visualizaciones paso a paso

Renombrar la primera página **Ventas**. Insertar tres tarjetas (una medida por tarjeta) y conservar el gráfico creado en 10.1.

| Visual | Campos | Agregación / formato |
|---|---|---|
| Tarjeta | Ingresos totales | Medida, 2 decimales |
| Tarjeta | Ventas registradas | Medida, entero |
| Tarjeta | Ticket promedio | Medida, 2 decimales |
| Columnas agrupadas | periodo / ingresos | Fecha sin jerarquía / suma |
| Segmentador | periodo | Entre fechas |

En **Control DevOps** insertar tarjetas y tabla:

| Visual | Campos | Agregación / formato |
|---|---|---|
| Tarjeta | Migraciones OK | Medida, entero |
| Tarjeta | Ambientes liberados | Medida, entero |
| Tarjeta | Avance v1 | Medida, porcentaje |
| Columnas agrupadas | herramienta / version / estado | Recuento de version; leyenda estado |
| Tabla | ambiente, version, aplicado_en | No resumir campos |

En el panel Visualizaciones seleccionar cada icono; arrastrar campos desde Datos; en Formato → General → Título asignar nombres claros. Activar etiquetas en los gráficos y acomodar tarjetas arriba, gráficos al centro y tabla abajo.

![Formato de visualización](../images/PBI/Capitulo4/img5.png)
*Referencia visual del curso Power BI, práctica 4. Los datos de la imagen no corresponden al laboratorio PostgreSQL.*

Opcional: si existen `v_monitor` o `v_frescura`, crear página Operación con tabla o tarjetas de sus columnas. Un informe Importar es una instantánea; pulsar Actualizar para obtener datos recientes, no es monitoreo en vivo.

### Tarea 6. Actualizar y conciliar

En Power BI: Inicio → Actualizar. Quitar filtros antes de comparar con SQL. En psql:

```sql
SELECT sum(ventas) AS ventas, sum(ingresos) AS ingresos,
 round(sum(ingresos)/nullif(sum(ventas),0),2) AS ticket
FROM lab_c10_devops.v_ventas;
SELECT herramienta,count(*) AS migraciones_ok FROM lab_c10_devops.v_migraciones WHERE estado='OK' GROUP BY herramienta;
SELECT count(DISTINCT ambiente) AS ambientes FROM lab_c10_devops.despliegues WHERE version='1.0.0';
```

Esperar 4 migraciones y 3 ambientes en una primera ejecución completa; avance 100%. Las ventas e ingresos deben coincidir con SQL, no con cifras de las diapositivas. Si no coinciden, revisar credenciales, actualización, filtros, tipos, relaciones y origen del DW. Guardar el PBIX local. No publicar en Power BI Service.

## Resultado esperado

DEV, QA y PROD simulados muestran la misma versión y evidencia registrada. Dos páginas de informe verifican negocio y gestión de cambios; opcionalmente, una tercera de operación. La aprobación manual es una demostración, no un control corporativo independiente. No se modificaron los datos históricos C8.

## Evidencias y comprobación

Capturas de QA, respaldo legible, aprobación, tres promociones, consultas de conciliación y dos páginas Power BI. Entregar código y evidencias autorizadas, no contraseñas ni datos confidenciales. La versión se conserva; ante errores revisar y aplicar una migración correctiva, no borrar los historiales.
