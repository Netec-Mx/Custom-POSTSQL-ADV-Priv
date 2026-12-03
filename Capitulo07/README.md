# Capítulo 7 · Seguridad y Cumplimiento

**Netec · PostgreSQL Avanzado · El Salvador · PostgreSQL 18 · Debian 13**

[⬅️ Capítulo 6](../Capitulo06/README.md) · [Práctica 6.4](../Capitulo06/Practica6-4/README.md) · [Repositorio general](../README.md) · [Comenzar práctica 7.1](Practica7-1/README.md)

## Continuidad

Comercial Andina ha optimizado sus consultas y reportes en el capítulo 6. La práctica 6.4 construyó `lab_c6_integrador.v_reporte_mensual` y `lab_c6_integrador.mv_reporte_mensual`, con CTE, ventanas, ranking regional y acumulados. En el conjunto sintético original existen 10.000 clientes, 200.000 pedidos y 180.000 pedidos confirmados. Se conserva `lab_storage` y el clúster principal del contenedor `postgres-ca-debian13-lab`.

La práctica 7.1 verifica los objetos y resultados de 6.4. En 7.2 se crea `lab_c7_integrador` como copia de trabajo de las columnas necesarias para seguridad, conservando identificadores, clientes, regiones, fechas, estados e importes. No se eliminan ni modifican tablas, índices, vistas o datos del capítulo 6. Las pruebas de escritura se revierten. La copia no se sincroniza automáticamente con el origen; si cambian los datos, registrar la nueva línea base.

**Navegación bidireccional:** el enlace de 7.1 apunta a `../../Capitulo06/Practica6-4/README.md`. Para que 6.4 también enlace hacia 7.1, añadir al README existente de 6.4, después de su cierre y consolidación, la siguiente línea (no se incluye una modificación de archivos del capítulo 6 en este paquete):

```markdown
[Capítulo 7 · Práctica 7.1 ➡️](../../Capitulo07/Practica7-1/README.md)
```

En el README general del capítulo 6 puede añadirse `[Capítulo 7 ➡️](../Capitulo07/README.md)`. Extraer la carpeta `Capitulo07` al mismo nivel que `Capitulo06` en el repositorio. No se entregan scripts independientes: todos los comandos y ejercicios están dentro de los README.

## Objetivo general

Implementar una estrategia de seguridad en profundidad en PostgreSQL 18, integrando autenticación, TLS, RLS, auditoría, roles, rutinas seguras, prevención de inyección SQL, cifrado y controles de gobernanza y cumplimiento basados en riesgos.

## Laboratorios

| Práctica | Tema | Acceso |
|---|---|---|
| 7.1 | Configuración Segura de PostgreSQL y SSL/TLS | [README](Practica7-1/README.md) |
| 7.2 | Implementación de Seguridad a Nivel de Fila (RLS) | [README](Practica7-2/README.md) |
| 7.3 | Auditoría de Actividades mediante pgaudit | [README](Practica7-3/README.md) |
| 7.4 | Gestión Segura de Roles, Permisos y SECURITY DEFINER | [README](Practica7-4/README.md) |
| 7.5 | Prevención de Inyección SQL en PL/pgSQL | [README](Practica7-5/README.md) |
| 7.6 | Diseño de Controles de Seguridad y Cumplimiento | [README](Practica7-6/README.md) |

## Preparación común

Desde PowerShell, entrar al contenedor existente. No modificar Compose, Dockerfile ni entrypoint.

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

```bash
# Bash dentro del contenedor: identificar y usar el clúster principal.
pg_lsclusters
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

En DBeaver utilizar la conexión existente a `localhost:55432`, si sigue publicado. Las órdenes de psql y Bash no se ejecutan en DBeaver. Ejecutar SQL en autocommit salvo transacciones explícitas. Mantener una sesión local administrativa durante cambios de red. Los cambios TLS y pgAudit afectan al clúster; coordinar recargas y reinicios, conservar respaldos y revisar los logs. No ejecutar en producción.

```sql
SELECT current_database(),current_setting('server_version'),pg_is_in_recovery();
SELECT to_regclass('lab_c6_integrador.pedidos'),
       to_regclass('lab_c6_integrador.clientes'),
       to_regclass('lab_c6_integrador.v_reporte_mensual'),
       to_regclass('lab_c6_integrador.mv_reporte_mensual');
```

Esperar `lab_storage`, 18.x, `false` y cuatro objetos no nulos. Si faltan, completar el capítulo 6 antes de continuar. No forzar conteos recreando datos. Se requieren privilegios de administración para configuración, creación de roles y extensiones; las pruebas de autorización se realizan con `SET ROLE` y roles sin superusuario. No utilizar una cuenta privilegiada para demostrar que RLS funciona. Los comandos de creación están pensados para una primera ejecución; si ya existen objetos, revisar su estado antes de repetir.

## Mapa de aprendizaje

```mermaid
flowchart LR
 A[6.4 Reportes analíticos] --> B[7.1 Red y TLS]
 B --> C[7.2 RLS regional]
 C --> D[7.3 pgAudit]
 D --> E[7.4 Roles y rutinas]
 E --> F[7.5 SQL dinámico seguro]
 F --> G[7.6 Controles y evidencias]
 G --> H[Evaluación y mejora]
```

## Fundamentos y glosario

| Tema | Conceptos y criterios |
|---|---|
| 7.1 Seguridad de Red y Control de Acceso | HBA, CIDR, SCRAM, autenticación, autorización, TLS y validación de certificados. |
| 7.2 Seguridad a Nivel de Fila (Row Level Security - RLS) | USING, WITH CHECK, políticas permisivas/restrictivas, denegación por defecto, FORCE RLS y BYPASSRLS. |
| 7.3 Auditoría de Cumplimiento mediante pgaudit | Auditoría de sesión/objetos, precarga, categorías, retención y protección de logs. |
| 7.4 SECURITY INVOKER vs SECURITY DEFINER | Contexto efectivo, propietario técnico, EXECUTE, search_path seguro y mínimo privilegio. |
| 7.5 Prevención de Inyección SQL en Código Dinámico | EXECUTE, USING, format, listas permitidas y pruebas negativas. |
| 7.6 Gestión de Roles y Principio de Mínimo Privilegio | LOGIN/NOLOGIN, membresías, GRANT/REVOKE y privilegios predeterminados. |
| 7.7 Cifrado de Datos en Reposo (At-Rest) | Cifrado de volumen, pgcrypto, claves, respaldos y limitaciones de TDE nativo. |
| 7.8 Seguridad y Cumplimiento con ISO 27001 | SGSI, evaluación de riesgos, Anexo A, SoA, evidencias y mejora continua. |
| 7.9 Gobernanza y Controles basados en NIST | CSF 2.0, perfiles actual/objetivo y catálogo SP 800-53 Rev. 5. |

## Dependencias y objetos acumulativos

| Práctica | Reutiliza | Conserva para la siguiente |
|---|---|---|
| 7.1 | Datos y vistas C6 | Rol `c7_conexion`, TLS y evidencia HBA |
| 7.2 | Clientes y pedidos C6 | Esquema C7, tablas, índices, roles Norte/Sur y políticas |
| 7.3 | Tablas y políticas C7 | Extensión pgAudit, configuración base y rol `c7_obj_audit` |
| 7.4 | RLS y auditoría | Roles `c7_reportes`, `c7_rutinas`, rutinas INVOKER/DEFINER y política de lectura técnica |
| 7.5 | Roles y tablas protegidas | Rutinas `contar_pedidos_seguro` y `buscar_pedidos_seguro` |
| 7.6 | Controles y evidencias anteriores | Matriz `controles`, pgcrypto y, si se autoriza, respaldo/restauración de verificación |

## Consolidación y ejercicio integrador

### Caso empresarial: informe regional seguro y trazable

La gerencia solicita verificar que el resumen de ventas confirmadas sigue siendo exacto, que un vendedor no puede acceder a otra región y que los controles cuentan con evidencia. Ejecutar después de las seis prácticas. Las siguientes consultas son de solo lectura; `SET ROLE` se ejecuta desde la sesión administrativa del laboratorio.

```sql
-- 1. Comprobar que los totales de la copia coinciden con el origen de 6.4.
WITH original AS (
  SELECT region,sum(cantidad)::bigint AS cantidad,sum(importe) AS importe
  FROM lab_c6_integrador.v_reporte_mensual GROUP BY region
), protegido AS (
  SELECT region,count(*) AS cantidad,sum(total) AS importe
  FROM lab_c7_integrador.pedidos WHERE estado='CONFIRMADO' GROUP BY region
)
SELECT coalesce(o.region,p.region) AS region,
       o.cantidad AS cantidad_c6,p.cantidad AS cantidad_c7,
       o.cantidad IS NOT DISTINCT FROM p.cantidad
       AND o.importe IS NOT DISTINCT FROM p.importe AS coincide
FROM original o FULL JOIN protegido p USING(region) ORDER BY 1;
-- 2. Verificar el acceso de ventas con RLS y SQL dinámico seguro.
SET ROLE c7_ventas_sur;
SELECT current_user,session_user;
SELECT count(*) AS filas_ajenas FROM lab_c7_integrador.pedidos WHERE region<>'Sur';
SELECT lab_c7_integrador.contar_pedidos_seguro('region','Norte') AS acceso_ajeno;
SELECT * FROM lab_c7_integrador.buscar_pedidos_seguro('CONFIRMADO','total',5);
RESET ROLE;
-- 3. Verificar delegación gerencial sin acceso directo a pedidos.
SELECT has_table_privilege('c7_reportes','lab_c7_integrador.pedidos','SELECT') AS acceso_directo;
SET ROLE c7_reportes;
SELECT * FROM lab_c7_integrador.resumen_definer('Sur');
RESET ROLE;
-- 4. Revisar estado de los controles, sin alterar ni inventar evidencias.
SELECT codigo,estado,responsable,fecha_revision FROM lab_c7_integrador.controles ORDER BY codigo;
SELECT estado,count(*) FROM lab_c7_integrador.controles GROUP BY estado;
```

Esperar coincidencia de los reportes si no hubo cambios legítimos en el origen, cero filas ajenas, cinco pedidos Sur en la carga original, acceso directo gerencial `false` y resumen Sur de 40.000 confirmados. Repetir la conexión TLS de 7.1 y consultar los registros de 7.3. Si una prueba no se realizó, dejarla pendiente; no declarar que un control es eficaz por su mera presencia en la matriz.

### Comprobación de conocimientos

1. ¿Por qué TLS y SCRAM son controles complementarios?
2. ¿Cómo interactúan GRANT, USING y WITH CHECK? ¿Qué roles omiten RLS?
3. ¿Qué diferencia existe entre un evento de auditoría y una transacción confirmada?
4. ¿Por qué SECURITY DEFINER necesita propietario dedicado, search_path seguro y EXECUTE restringido?
5. ¿Qué diferencia existe entre `%I`, `%L` y `USING`? ¿Por qué sigue siendo necesaria una lista permitida?
6. ¿Qué protege el cifrado de volumen y qué no protege cuando está montado?
7. ¿Cómo se relacionan la matriz de controles, el SGSI, la SoA y los perfiles NIST?

### Evaluación integradora (100 puntos)

| Criterio | Puntos |
|---|---:|
| Configuración y pruebas TLS / HBA | 15 |
| RLS: lecturas, escrituras y aislamiento | 20 |
| Auditoría y evidencias protegidas | 15 |
| Roles, privilegios y rutinas seguras | 20 |
| Parametrización y pruebas negativas | 15 |
| Matriz, cifrado y plan de mejora | 15 |

### Resumen y cierre

La seguridad de PostgreSQL requiere defensa en profundidad: red y autenticación, autorización por objetos y filas, trazabilidad, rutinas de mínimo privilegio, separación de código y datos, protección de almacenamiento y recuperación. ISO/IEC 27001 y NIST orientan la gestión de riesgos y evidencias, pero no certifican por sí mismos un motor de base de datos. Una configuración debe probarse con casos positivos y negativos, documentarse y revisarse periódicamente.

### Conservación y diagnóstico final

No se requiere limpieza para continuar el curso. Conservar el esquema C7, los roles y las evidencias. No ejecutar `DROP SCHEMA ... CASCADE`, `DROP OWNED` ni eliminar bases previas. Las configuraciones TLS y pgAudit se conservan si son necesarias para el curso; si deben revertirse, utilizar los respaldos y procedimientos de 7.1 y 7.3 con autorización. Las claves privadas, respaldos cifrados y logs no se publican en Git. Revisar las bases de verificación y el espacio ocupado antes de cualquier limpieza autorizada.

```sql
SELECT schemaname,tablename FROM pg_tables WHERE schemaname='lab_c7_integrador';
SELECT pg_size_pretty(sum(pg_total_relation_size(relid))) AS espacio_tablas
FROM pg_stat_user_tables WHERE schemaname='lab_c7_integrador';
```

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *PostgreSQL 18 documentation*. https://www.postgresql.org/docs/18/

PostgreSQL Global Development Group. (s. f.-b). *Client authentication*. https://www.postgresql.org/docs/18/client-authentication.html

PostgreSQL Global Development Group. (s. f.-c). *Row security policies*. https://www.postgresql.org/docs/18/ddl-rowsecurity.html

PostgreSQL Global Development Group. (s. f.-d). *CREATE FUNCTION*. https://www.postgresql.org/docs/18/sql-createfunction.html

PostgreSQL Global Development Group. (s. f.-e). *pgcrypto*. https://www.postgresql.org/docs/18/pgcrypto.html

pgAudit Project. (s. f.). *PostgreSQL Audit Extension (pgAudit), REL_18_STABLE*. GitHub. https://github.com/pgaudit/pgaudit/tree/REL_18_STABLE

International Organization for Standardization. (2022). *ISO/IEC 27001:2022*. https://www.iso.org/standard/27001

National Institute of Standards and Technology. (2024). *The NIST Cybersecurity Framework (CSF) 2.0* (NIST CSWP 29). https://doi.org/10.6028/NIST.CSWP.29

Joint Task Force. (2020). *Security and privacy controls for information systems and organizations* (NIST SP 800-53 Rev. 5). National Institute of Standards and Technology. https://doi.org/10.6028/NIST.SP.800-53r5

[⬅️ Capítulo 6](../Capitulo06/README.md) · [Repositorio general](../README.md) · [Comenzar práctica 7.1](Practica7-1/README.md)
