# Práctica 7.4. Gestión Segura de Roles, Permisos y SECURITY DEFINER

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica7-3/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-5/README.md)

## Objetivo

Administrar roles y privilegios mediante mínimo privilegio y delegación controlada, comparando SECURITY INVOKER y SECURITY DEFINER sobre los datos protegidos.

Duración sugerida: 60–75 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[RLS y auditoría] --> B[Roles funcionales]
 B --> C[Rutina INVOKER]
 C --> D[Rutina DEFINER]
 D --> E[Pruebas de privilegios]
```

## Preparación común

Trabajar en el contenedor existente, con PostgreSQL 18 y Debian 13. No modificar Compose, Dockerfile ni entrypoint. No ejecutar en réplicas ni en clústeres de HA. Las pruebas de seguridad se realizan exclusivamente en el laboratorio.

**PowerShell (equipo anfitrión):**

```powershell
docker exec -it -u root postgres-ca-debian13-lab bash
```

**Bash (dentro del contenedor):**

```bash
# Identificar el clúster principal y su puerto; debe estar online.
pg_lsclusters
# Entrar por el socket local como administrador del laboratorio.
runuser -u postgres -- psql -X -p 5432 -d lab_storage -v ON_ERROR_STOP=1
```

**SQL (psql o DBeaver):**

```sql
-- Confirmar que se trabaja en el servidor correcto y no en una réplica.
SELECT current_database() AS base,
       current_setting('server_version') AS version,
       pg_is_in_recovery() AS replica;
```

Esperar `lab_storage`, versión 18.x y `false`. DBeaver utiliza la conexión existente a `localhost:55432` si sigue publicado; después de configurar TLS puede requerir actualizar la confianza del certificado. Ejecutar SQL en autocommit salvo transacciones explícitas. Los comandos Bash y las órdenes de psql (`\q`, `\password`, `\gexec`) no se ejecutan en el editor SQL de DBeaver. Mantener una sesión administrativa local para recuperación. Ejecutar las tareas de creación una sola vez; si ya existen objetos `c7_*`, revisar sus definiciones antes de continuar, sin borrarlos ni recrearlos a ciegas.

## Caso empresarial y fundamentos

La gerencia requiere un resumen de ventas confirmadas por región, como en 6.4, sin acceso a pedidos individuales. Los vendedores conservan su aislamiento regional. Se delegará únicamente el cálculo agregado a un rol técnico, sin convertirlo en superusuario ni otorgarle BYPASSRLS.

| Concepto | Criterio |
|---|---|
| LOGIN / NOLOGIN | Identidad de conexión frente a agrupación de privilegios. |
| SECURITY INVOKER | Ejecuta con los privilegios efectivos del invocador; es el valor predeterminado. |
| SECURITY DEFINER | Ejecuta con los privilegios del propietario de la rutina, incluidas las políticas RLS que le correspondan. |
| `CURRENT_USER` / `SESSION_USER` | Rol efectivo y rol de sesión, respectivamente. |
| `search_path` | Debe incluir solo esquemas confiables y `pg_temp` al final en rutinas privilegiadas. |
| `EXECUTE` | Permite invocar una rutina; no equivale a acceso directo a sus tablas. |

## Tarea 1. Inventario y diseño de roles

```sql
-- Revisar roles y atributos sin consultar contraseñas.
SELECT rolname,rolcanlogin,rolsuper,rolcreaterole,rolbypassrls
FROM pg_roles WHERE rolname LIKE 'c7_%' ORDER BY rolname;
-- Verificar que las tablas siguen protegidas por RLS.
SELECT relname,relrowsecurity,relforcerowsecurity
FROM pg_class WHERE relnamespace='lab_c7_integrador'::regnamespace
AND relname IN ('clientes','pedidos');
CREATE ROLE c7_reportes NOLOGIN NOSUPERUSER NOBYPASSRLS;
CREATE ROLE c7_rutinas NOLOGIN NOSUPERUSER NOCREATEROLE NOCREATEDB NOBYPASSRLS;
GRANT USAGE ON SCHEMA lab_c7_integrador TO c7_reportes,c7_rutinas;
-- El propietario técnico solo necesita tres columnas para agregar ventas.
GRANT SELECT(region,estado,total) ON lab_c7_integrador.pedidos TO c7_rutinas;
-- La política se aplica únicamente al rol técnico y solo para SELECT.
CREATE POLICY c7_pedidos_resumen ON lab_c7_integrador.pedidos
  FOR SELECT TO c7_rutinas USING (true);
-- El rol de gerencia no recibe SELECT sobre pedidos ni membresía en c7_rutinas.
SELECT has_table_privilege('c7_reportes','lab_c7_integrador.pedidos','SELECT') AS acceso_tabla,
       has_column_privilege('c7_rutinas','lab_c7_integrador.pedidos','total','SELECT') AS acceso_total,
       has_column_privilege('c7_rutinas','lab_c7_integrador.pedidos','id_cliente','SELECT') AS acceso_cliente;
```

Esperar `false`, `true`, `false` respectivamente. Si aparecen privilegios inesperados, revisar PUBLIC y membresías. El rol técnico tiene visibilidad regional global exclusivamente para las columnas concedidas. No concederlo a usuarios de aplicación.

## Tarea 2. Comparar una rutina INVOKER con una DEFINER

Crear las dos rutinas dentro de una sola transacción para que no exista una ventana de ejecución pública. Ambas calculan el mismo resumen; solo cambia el contexto de seguridad. Se valida la región contra los cuatro valores del caso empresarial.

```sql
BEGIN;
-- Función de comparación: requiere permisos del invocador.
CREATE FUNCTION lab_c7_integrador.resumen_invoker(p_region text)
RETURNS TABLE(region text,cantidad bigint,importe numeric)
LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, lab_c7_integrador, pg_temp
AS $$
BEGIN
    IF p_region IS NULL OR p_region NOT IN ('Centro','Norte','Sur','Occidente') THEN
        RAISE EXCEPTION 'Región no autorizada' USING ERRCODE='22023';
    END IF;
    RETURN QUERY
    SELECT p.region,count(*),sum(p.total)
    FROM lab_c7_integrador.pedidos p
    WHERE p.region=p_region AND p.estado='CONFIRMADO'
    GROUP BY p.region;
END;
$$;
-- Función delegada: el propietario técnico ejecutará la consulta.
CREATE FUNCTION lab_c7_integrador.resumen_definer(p_region text)
RETURNS TABLE(region text,cantidad bigint,importe numeric)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, lab_c7_integrador, pg_temp
AS $$
BEGIN
    IF p_region IS NULL OR p_region NOT IN ('Centro','Norte','Sur','Occidente') THEN
        RAISE EXCEPTION 'Región no autorizada' USING ERRCODE='22023';
    END IF;
    RETURN QUERY
    SELECT p.region,count(*),sum(p.total)
    FROM lab_c7_integrador.pedidos p
    WHERE p.region=p_region AND p.estado='CONFIRMADO'
    GROUP BY p.region;
END;
$$;
-- Permiso CREATE temporal para transferir la propiedad; revocarlo después.
GRANT CREATE ON SCHEMA lab_c7_integrador TO c7_rutinas;
ALTER FUNCTION lab_c7_integrador.resumen_definer(text) OWNER TO c7_rutinas;
REVOKE CREATE ON SCHEMA lab_c7_integrador FROM c7_rutinas;
-- Eliminar el EXECUTE predeterminado de PUBLIC en ambas rutinas.
REVOKE ALL ON FUNCTION lab_c7_integrador.resumen_invoker(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION lab_c7_integrador.resumen_definer(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION lab_c7_integrador.resumen_invoker(text) TO c7_reportes,c7_ventas_norte;
GRANT EXECUTE ON FUNCTION lab_c7_integrador.resumen_definer(text) TO c7_reportes;
COMMIT;
```

El esquema no debe permitir CREATE a usuarios no confiables. El rol `c7_reportes` puede consultar cualquiera de las cuatro regiones porque ese es el requisito de gerencia. No conceder esta rutina a vendedores: permitiría acceder a agregados de otras regiones. La función no expone identificadores ni nombres de clientes.

## Tarea 3. Pruebas positivas y negativas

```sql
SET ROLE c7_reportes;
SELECT current_user,session_user;
-- INVOKER debe fallar porque c7_reportes no tiene SELECT sobre pedidos.
DO $$
BEGIN
    BEGIN
        PERFORM * FROM lab_c7_integrador.resumen_invoker('Norte');
        RAISE EXCEPTION 'FALLO: INVOKER no debía acceder a pedidos';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: INVOKER rechazado (42501)';
    END;
    BEGIN
        PERFORM 1 FROM lab_c7_integrador.pedidos LIMIT 1;
        RAISE EXCEPTION 'FALLO: acceso directo permitido';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: acceso directo rechazado (42501)';
    END;
END $$;
-- DEFINER permite únicamente el cálculo agregado autorizado.
SELECT * FROM lab_c7_integrador.resumen_definer('Norte');
SELECT * FROM lab_c7_integrador.resumen_definer('Sur');
-- Validación de entrada: capturar únicamente SQLSTATE 22023.
DO $$
BEGIN
    BEGIN
        PERFORM * FROM lab_c7_integrador.resumen_definer('Desconocida');
        RAISE EXCEPTION 'FALLO: región inválida aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: región inválida rechazada';
    END;
END $$;
RESET ROLE;
SET ROLE c7_ventas_norte;
-- INVOKER respeta la política del vendedor.
SELECT * FROM lab_c7_integrador.resumen_invoker('Norte');
SELECT * FROM lab_c7_integrador.resumen_invoker('Sur'); -- 0 filas
DO $$
BEGIN
    BEGIN
        PERFORM * FROM lab_c7_integrador.resumen_definer('Sur');
        RAISE EXCEPTION 'FALLO: vendedor pudo ejecutar rutina gerencial';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: EXECUTE de DEFINER rechazado';
    END;
END $$;
RESET ROLE;
```

En la carga original se esperan 50.000 confirmados en Norte y 40.000 en Sur para la rutina DEFINER. La rutina INVOKER ejecutada por Norte devuelve cero filas al solicitar Sur. Si los resultados difieren, comprobar el rol efectivo, las políticas y la línea base.

## Tarea 4. Comparar con el reporte del capítulo 6

```sql
-- Como administrador, comprobar exactitud respecto a la vista original de 6.4.
WITH original AS (
    SELECT region,sum(cantidad)::bigint AS cantidad,sum(importe) AS importe
    FROM lab_c6_integrador.v_reporte_mensual GROUP BY region
), delegado AS (
    SELECT r.* FROM (VALUES ('Centro'),('Norte'),('Sur'),('Occidente')) AS v(region)
    CROSS JOIN LATERAL lab_c7_integrador.resumen_definer(v.region) r
)
SELECT coalesce(o.region,d.region) AS region,o.cantidad AS original,d.cantidad AS delegado,
       o.importe IS NOT DISTINCT FROM d.importe
       AND o.cantidad IS NOT DISTINCT FROM d.cantidad AS coincide
FROM original o FULL JOIN delegado d USING (region) ORDER BY 1;
```

Esperar `coincide=true` en todas las regiones si la copia C7 no cambió desde 7.2. No confundir diferencia legítima de datos con un fallo de permisos. Si se realizaron cambios fuera de las transacciones de prueba, comparar contra la línea base registrada.

## Tarea 5. Privilegios efectivos y predeterminados

```sql
-- Comprobar propietario, modo de ejecución, search_path y ACL.
SELECT p.proname,pg_get_userbyid(p.proowner) AS propietario,
       p.prosecdef AS security_definer,p.proconfig,p.proacl
FROM pg_proc p WHERE p.pronamespace='lab_c7_integrador'::regnamespace
AND p.proname IN ('resumen_invoker','resumen_definer');
SELECT has_function_privilege('c7_reportes','lab_c7_integrador.resumen_definer(text)','EXECUTE') AS gerencia,
       has_function_privilege('c7_ventas_norte','lab_c7_integrador.resumen_definer(text)','EXECUTE') AS ventas;
-- Evitar que futuras funciones creadas por postgres tengan EXECUTE público.
-- La revocación global se demuestra de forma reversible, pues los defaults por
-- esquema no pueden quitar un privilegio concedido por el default global.
BEGIN;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
CREATE FUNCTION lab_c7_integrador.demo_default() RETURNS integer
LANGUAGE sql AS 'SELECT 1';
SELECT has_function_privilege('c7_reportes','lab_c7_integrador.demo_default()','EXECUTE') AS permitido;
ROLLBACK;
```

Esperar `gerencia=true`, `ventas=false`, `permitido=false`. Los privilegios predeterminados se aplican a objetos futuros creados por el rol indicado, no a objetos existentes; el ROLLBACK conserva la configuración previa. En producción, acordar el alcance de los cambios de defaults con el DBA.

## Resultado esperado y evidencias

| Prueba | Resultado esperado | Observado |
|---|---|---|
| Acceso directo de gerencia | 42501 | |
| INVOKER por gerencia | 42501 | |
| DEFINER por gerencia | Resumen agregado correcto | |
| INVOKER por Norte para Sur | 0 filas | |
| DEFINER por vendedor | 42501 | |
| Región inválida | 22023 | |
| Propietario técnico | NOLOGIN, sin BYPASSRLS | |

**Reto:** proponer una rutina que devuelva únicamente cantidad e importe mensual, sin permitir acceso a filas individuales. Justificar propietario, columnas, política RLS y EXECUTE. No cambiar el propietario de la tabla para resolver errores de permisos.

**Diagnóstico:** `42501` puede indicar ausencia de USAGE, SELECT o EXECUTE; revisar cada nivel. Si la función devuelve cero filas, verificar la política del propietario y FORCE RLS. Ante `25P02`, ROLLBACK; después RESET ROLE. Conservar roles, políticas y rutinas para 7.5 y 7.6.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *CREATE FUNCTION*. https://www.postgresql.org/docs/18/sql-createfunction.html

PostgreSQL Global Development Group. (s. f.-b). *Database roles*. https://www.postgresql.org/docs/18/user-manag.html

PostgreSQL Global Development Group. (s. f.-c). *ALTER DEFAULT PRIVILEGES*. https://www.postgresql.org/docs/18/sql-alterdefaultprivileges.html

PostgreSQL Global Development Group. (s. f.-d). *Row security policies*. https://www.postgresql.org/docs/18/ddl-rowsecurity.html

[⬅️ Anterior](../Practica7-3/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-5/README.md)
