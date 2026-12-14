# Capítulo 10 · Automatización, DevOps y Gestión de Cambios

**Netec · PostgreSQL Avanzado · El Salvador · PostgreSQL 18 · Debian 13**

[⬅️ Capítulo 9](../Capitulo09/README.md) · [Práctica 9.4](../Capitulo09/Practica9-4/README.md) · [Repositorio general](../README.md) · [Comenzar práctica 10.1](Practica10-1/README.md)

## Continuidad
Comercial Andina necesita versionar el contrato de datos de sus reportes, aplicar migraciones y liberar cambios con evidencia. Se conserva `lab_storage`, el contenedor `postgres-ca-debian13-lab`, el clúster `18/main`, puerto 5432 interno y 55432 publicado originalmente. No se altera Docker Compose, Dockerfile, TLS, RLS, pgAudit ni estadísticas anteriores. No se crean pedidos nuevos.

El DW oficial C8 utiliza `lab_c8_dw.fact_pedido` y `v_kpi_mensual` (pedidos confirmados). La demostración corta de clase usa `fact_ventas`; el script detecta ambas variantes, prioriza la oficial y comunica el origen. Los valores reales prevalecen sobre las cifras ilustrativas de las diapositivas. El C9 puede aportar frescura del DW o monitoreo si las vistas correspondientes existen.

## Objetivo general
Implementar un flujo local reproducible de gestión de cambios con Git, Liquibase, Flyway, validación automatizada y promoción DEV–QA–PROD; comprobar indicadores en Power BI Desktop sin publicar en la nube.

## Laboratorios
| Práctica | Tema | Duración orientativa |
|---|---|---:|
| [10.1](Practica10-1/README.md) | Versionamiento de objetos PostgreSQL con Git | 60 min |
| [10.2](Practica10-2/README.md) | Automatización de migraciones con Liquibase | 90 min |
| [10.3](Practica10-3/README.md) | Gestión de migraciones con Flyway | 90 min |
| [10.4](Practica10-4/README.md) | Diseño de una tubería CI/CD | 90 min |
| [10.5](Practica10-5/README.md) | Despliegue controlado y Power BI | 90 min |

Total: 120–160 minutos, sin instalaciones ni solución de incidencias.

## Mapa de aprendizaje
```mermaid
flowchart LR
 A[DW C8 y monitoreo C9] --> B[10.1 Git y contrato BI]
 B --> C[10.2 Liquibase]
 C --> D[10.3 Flyway e historial]
 D --> E[10.4 CI local y pruebas]
 E --> F[10.5 DEV QA PROD]
 F --> G[Power BI Desktop y conciliación]
```

## Preparación común
1. Extraer `Capitulo10` junto a `Capitulo09` en el repositorio académico. Para ejecutar, copiar **todo el contenido de `recursos/`** (incluidos archivos ocultos) a una carpeta de trabajo nueva, por ejemplo `C:\Netec\lab_c10_devops`. No inicializar Git dentro del repositorio académico compartido. Ejecutar los comandos PowerShell desde esa carpeta.
2. Windows: instalar Git, cliente PostgreSQL 18 (`psql`, `pg_dump`, `pg_restore` en PATH), Liquibase Community CLI compatible con PostgreSQL 18 y su Java requerido, Flyway CLI con soporte PostgreSQL 18, y Power BI Desktop. Usar distribuciones oficiales enlazadas abajo, sin necesidad de licencia comercial para las operaciones básicas propuestas. No instalar otro servidor PostgreSQL para este ejercicio. Registrar versiones exactas y comprobar compatibilidad antes de clase.
3. PowerShell:
```powershell
docker ps --filter name=postgres-ca-debian13-lab
docker port postgres-ca-debian13-lab
Test-NetConnection 127.0.0.1 -Port 55432
git --version
psql --version
pg_dump --version
liquibase --version
flyway -v
```
4. En caso de duda sobre el clúster, ejecutar `docker exec -it -u root postgres-ca-debian13-lab bash`, luego en Bash `pg_lsclusters` y `runuser -u postgres -- psql -X -p 5432 -d lab_storage`. Salir con `\q` y `exit`. Los archivos del anfitrión no se encuentran automáticamente dentro del contenedor.
5. Desde PowerShell, establecer conexión (ajustar el puerto a la salida de Docker si difiere):
```powershell
$env:PGHOST = '127.0.0.1'
$env:PGPORT = '55432'
$env:PGDATABASE = 'lab_storage'
$env:PGUSER = 'postgres'
psql -X -v ON_ERROR_STOP=1 -f sql/00_preflight.sql
```
Se solicitará la contraseña de PostgreSQL. Si el servidor requiere TLS, conservar la política existente y configurar el certificado CA y el nombre de servidor que coincida con el certificado (por ejemplo mediante PGSSLROOTCERT y PGSSLMODE=verify-full). Configurar también la confianza en Java/JDBC y Windows para cada cliente; no desactivar TLS ni modificar pg_hba.conf para resolver errores de certificado. Si los comandos no están en PATH, abrir otra terminal después de instalar o utilizar su ruta absoluta.

## Reglas de seguridad y evidencias
Solo laboratorio autorizado. `postgres` se usa para simplificar el DDL local; Power BI usa un lector dedicado. En producción se requieren roles de migración limitados, aprobación independiente y separación física. DEV/QA/PROD son esquemas de simulación, no entornos reales. No guardar credenciales, respaldos, datos sensibles o PBIX en Git. No editar migraciones aplicadas ni ejecutar clean, DROP CASCADE o resets de historial. Si existen objetos C10 ajenos, detenerse y revisar su estructura. Los resultados de primera ejecución se identifican como tales.

## Referencias
- [PostgreSQL 18 – psql](https://www.postgresql.org/docs/18/app-psql.html) y [pg_dump](https://www.postgresql.org/docs/18/app-pgdump.html)
- [Git](https://git-scm.com/doc)
- [Liquibase Community](https://docs.liquibase.com/community/reference-guide-5-0/init-update-and-rollback-commands/update)
- [Flyway CLI](https://documentation.red-gate.com/flyway/reference/usage/command-line) y [PostgreSQL](https://documentation.red-gate.com/flyway/reference/database-driver-reference/postgresql-database)
- [GitHub Actions](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax)
- [Power BI – conector PostgreSQL](https://learn.microsoft.com/es-es/power-query/connectors/postgresql)
- Material de referencia suministrado: presentación C10, README C9, presentación C8 y PBI-BAS.zip (prácticas 1 y 4). Las capturas originales muestran datos de Excel; se usan para explicar la interfaz, no como evidencia de ejecución C10.

## Enlace desde el capítulo anterior
Añadir al final de `Capitulo09/Practica9-4/README.md`, sin reemplazar el archivo:
```markdown
[Capítulo 10 · Práctica 10.1 ➡️](../../Capitulo10/Practica10-1/README.md)
```
