# Práctica 7.5. Prevención de Inyección SQL en PL/pgSQL

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica7-4/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-6/README.md)

## Objetivo

Construir rutinas PL/pgSQL con SQL dinámico seguro, validación de identificadores y parametrización de valores, conservando las restricciones RLS.

Duración sugerida: 50–65 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Entrada de usuario] --> B[Validar estructura]
 B --> C[format y USING]
 C --> D[Ejecutar con RLS]
 D --> E[Pruebas negativas]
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

Los vendedores necesitan consultar pedidos mediante filtros y ordenamientos seleccionables. La aplicación no debe permitir que un valor de entrada modifique la estructura de la consulta. Las rutinas usarán SECURITY INVOKER, de modo que las políticas de 7.2 continúen aplicándose.

| Elemento | Uso correcto |
|---|---|
| `EXECUTE` | Ejecuta una sentencia dinámica y la planifica en cada ejecución. |
| `USING` | Vincula valores a `$1`, `$2`, etc., en comandos compatibles. |
| `format('%I',...)` | Representa un identificador SQL; no verifica que esté autorizado. |
| `format('%L',...)` | Representa un literal SQL cuando no es posible parametrizarlo. |
| Lista permitida | Limita tablas, columnas y operaciones a las necesidades de negocio. |
| SECURITY INVOKER | Mantiene los permisos y las políticas del rol efectivo. |

## Tarea 1. Reconocer la diferencia entre código y datos

No crear una rutina vulnerable persistente. Se mostrará el texto que produciría una concatenación insegura, sin ejecutarlo. La entrada sintética es deliberadamente no válida como estado comercial.

```sql
-- Ejemplo inseguro: se construye texto, pero NO se ejecuta.
WITH entrada(valor) AS (VALUES ('CONFIRMADO'' OR ''1''=''1'))
SELECT $sql$SELECT count(*) FROM lab_c7_integrador.pedidos WHERE estado = '$sql$
       || valor || chr(39) AS texto_inseguro
FROM entrada;
-- Contraste: el valor se representa como literal, no como estructura.
WITH entrada(valor) AS (VALUES ('CONFIRMADO'' OR ''1''=''1'))
SELECT format('SELECT count(*) FROM lab_c7_integrador.pedidos WHERE estado = %L',valor)
       AS texto_con_literal
FROM entrada;
```

El primer texto altera el predicado; el segundo mantiene el valor como un único literal. En comandos que admiten parámetros, se prefiere `USING` porque evita interpolar el valor en la sentencia. No ejecutar pruebas sobre sistemas externos ni con datos reales.

## Tarea 2. Crear un contador dinámico seguro

```sql
BEGIN;
CREATE FUNCTION lab_c7_integrador.contar_pedidos_seguro(p_columna text,p_valor text)
RETURNS bigint
LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, lab_c7_integrador, pg_temp
AS $$
DECLARE
    v_sql text;
    v_cantidad bigint;
BEGIN
    -- Solo columnas de texto autorizadas; no permitir identificadores arbitrarios.
    IF p_columna IS NULL OR p_columna NOT IN ('estado','region') THEN
        RAISE EXCEPTION 'Columna no permitida' USING ERRCODE='22023';
    END IF;
    IF p_valor IS NULL OR length(p_valor)>100 THEN
        RAISE EXCEPTION 'Valor de búsqueda inválido' USING ERRCODE='22023';
    END IF;
    -- Esquema y tabla son fijos; %I representa únicamente identificadores.
    -- $1 es un parámetro del SQL dinámico, no una concatenación de texto.
    v_sql := format('SELECT count(*) FROM %I.%I WHERE %I = $1',
                    'lab_c7_integrador','pedidos',p_columna);
    EXECUTE v_sql INTO v_cantidad USING p_valor;
    RETURN v_cantidad;
END;
$$;
REVOKE ALL ON FUNCTION lab_c7_integrador.contar_pedidos_seguro(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION lab_c7_integrador.contar_pedidos_seguro(text,text)
TO c7_ventas_norte,c7_ventas_sur;
COMMIT;
```

La función no valida que el estado exista porque una búsqueda sin coincidencias debe devolver cero. La aplicación puede añadir una lista de estados permitidos si el requisito empresarial lo exige. `USING` no sirve para sustituir nombres de tablas o columnas; esos elementos requieren construcción estructural segura.

## Tarea 3. Verificar parametrización y aislamiento

```sql
SET ROLE c7_ventas_norte;
-- Comparar la rutina con una consulta estática bajo el mismo rol.
SELECT lab_c7_integrador.contar_pedidos_seguro('estado','CONFIRMADO') AS dinamico,
       (SELECT count(*) FROM lab_c7_integrador.pedidos WHERE estado='CONFIRMADO') AS estatico;
-- El valor se trata como texto: no altera el predicado, debe devolver cero.
SELECT lab_c7_integrador.contar_pedidos_seguro('estado','CONFIRMADO'' OR ''1''=''1') AS entrada_sintetica;
-- Un apóstrofo ordinario tampoco altera la estructura SQL.
SELECT lab_c7_integrador.contar_pedidos_seguro('estado','O''Reilly') AS sin_coincidencia;
-- Aunque la consulta es válida, RLS impide ver Sur.
SELECT lab_c7_integrador.contar_pedidos_seguro('region','Sur') AS region_ajena;
DO $$
BEGIN
    BEGIN
        PERFORM lab_c7_integrador.contar_pedidos_seguro('id_cliente','1');
        RAISE EXCEPTION 'FALLO: columna no autorizada aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: identificador rechazado (22023)';
    END;
    BEGIN
        PERFORM lab_c7_integrador.contar_pedidos_seguro(NULL,'CONFIRMADO');
        RAISE EXCEPTION 'FALLO: columna NULL aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: parámetro NULL rechazado';
    END;
END $$;
RESET ROLE;
SET ROLE c7_ventas_sur;
SELECT lab_c7_integrador.contar_pedidos_seguro('estado','CONFIRMADO') AS confirmados_sur;
SELECT lab_c7_integrador.contar_pedidos_seguro('region','Norte') AS region_ajena;
RESET ROLE;
```

En la carga original se esperan 50.000 confirmados Norte y 40.000 Sur. Las búsquedas de región ajena y los valores sintéticos deben devolver cero. No se modifica ningún pedido.

## Tarea 4. Reporte dinámico con ordenamiento y límite controlados

```sql
BEGIN;
CREATE FUNCTION lab_c7_integrador.buscar_pedidos_seguro(
    p_estado text,p_orden text,p_limite integer DEFAULT 10)
RETURNS TABLE(id_pedido bigint,region text,total numeric,fecha date)
LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, lab_c7_integrador, pg_temp
AS $$
BEGIN
    -- Validar la regla empresarial antes de construir SQL.
    IF p_estado IS NULL OR p_estado NOT IN ('CONFIRMADO','PENDIENTE') THEN
        RAISE EXCEPTION 'Estado no permitido' USING ERRCODE='22023';
    END IF;
    IF p_orden IS NULL OR p_orden NOT IN ('fecha','total','id_pedido') THEN
        RAISE EXCEPTION 'Orden no permitido' USING ERRCODE='22023';
    END IF;
    IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN
        RAISE EXCEPTION 'Límite fuera del rango 1 a 100' USING ERRCODE='22023';
    END IF;
    -- Orden fijo ASC y desempate por id; valores mediante parámetros.
    RETURN QUERY EXECUTE format(
        'SELECT p.id_pedido,p.region,p.total,p.fecha
         FROM lab_c7_integrador.pedidos p
         WHERE p.estado=$1 ORDER BY p.%I ASC,p.id_pedido ASC LIMIT $2',p_orden)
        USING p_estado,p_limite;
END;
$$;
REVOKE ALL ON FUNCTION lab_c7_integrador.buscar_pedidos_seguro(text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION lab_c7_integrador.buscar_pedidos_seguro(text,text,integer)
TO c7_ventas_norte,c7_ventas_sur;
COMMIT;
SET ROLE c7_ventas_sur;
SELECT * FROM lab_c7_integrador.buscar_pedidos_seguro('CONFIRMADO','total',5);
SELECT * FROM lab_c7_integrador.buscar_pedidos_seguro('PENDIENTE','fecha',5);
-- Verificar que no se expone otra región ni se supera el límite.
SELECT count(*) AS filas,bool_and(region='Sur') AS solo_sur
FROM lab_c7_integrador.buscar_pedidos_seguro('CONFIRMADO','fecha',10);
DO $$
BEGIN
    BEGIN
        PERFORM * FROM lab_c7_integrador.buscar_pedidos_seguro('CONFIRMADO','total DESC',5);
        RAISE EXCEPTION 'FALLO: estructura no permitida aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: orden inválido rechazado';
    END;
    BEGIN
        PERFORM * FROM lab_c7_integrador.buscar_pedidos_seguro('CONFIRMADO','total',101);
        RAISE EXCEPTION 'FALLO: límite excesivo aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: límite inválido rechazado';
    END;
END $$;
RESET ROLE;
```

Esperar hasta cinco filas por consulta y `solo_sur=true` con diez filas en la carga original. No añadir `ASC/DESC` directamente desde una entrada: si se requiere dirección variable, mapear opciones autorizadas a palabras clave fijas.

## Tarea 5. Revisar auditoría y privilegios

```sql
-- Inventario de rutinas y modo de ejecución: ambas deben ser INVOKER.
SELECT proname,prosecdef,proconfig,proacl FROM pg_proc
WHERE pronamespace='lab_c7_integrador'::regnamespace
AND proname IN ('contar_pedidos_seguro','buscar_pedidos_seguro');
SELECT has_function_privilege('c7_ventas_sur',
 'lab_c7_integrador.contar_pedidos_seguro(text,text)','EXECUTE') AS ventas,
 has_function_privilege('c7_conexion',
 'lab_c7_integrador.contar_pedidos_seguro(text,text)','EXECUTE') AS conexion;
-- La auditoría base de 7.3 registra DDL y cambios de privilegios.
SHOW pgaudit.log;
-- Opcional, solo en una sesión administrativa: auditar llamadas y lecturas.
SET pgaudit.log='function,read';
SET ROLE c7_ventas_norte;
SELECT lab_c7_integrador.contar_pedidos_seguro('estado','CONFIRMADO');
RESET ROLE;
RESET pgaudit.log;
```

Consultar los logs según 7.3 y registrar únicamente evidencias sintéticas. No activar registro de parámetros en producción sin una evaluación de exposición de datos.

## Resultado esperado y evidencias

| Prueba | Resultado esperado | Observado |
|---|---|---|
| Consulta parametrizada | Igual a consulta estática | |
| Entrada con comillas | 0 filas, sin alterar predicado | |
| Columna u orden no autorizado | 22023 | |
| Región ajena | 0 filas | |
| Límite superior a 100 | 22023 | |
| Rutinas | SECURITY INVOKER, EXECUTE restringido | |

**Reto:** añadir un filtro de intervalo de fechas con dos parámetros `date`, validando fecha inicial y final, sin concatenar los valores. Comparar con una consulta estática y comprobar RLS. No se necesita crear tablas adicionales.

**Diagnóstico:** `42601` indica error de sintaxis; revisar el texto construido sin imprimir secretos. `42P02` puede indicar parámetro inexistente; verificar la cantidad y orden de `USING`. `22023` corresponde a validación de negocio; `42501` a privilegios. Conservar las rutinas para la matriz de 7.6.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *PL/pgSQL statements: Executing dynamic commands*. https://www.postgresql.org/docs/18/plpgsql-statements.html#PLPGSQL-STATEMENTS-EXECUTING-DYN

PostgreSQL Global Development Group. (s. f.-b). *String functions and operators: format*. https://www.postgresql.org/docs/18/functions-string.html#FUNCTIONS-STRING-FORMAT

PostgreSQL Global Development Group. (s. f.-c). *CREATE FUNCTION*. https://www.postgresql.org/docs/18/sql-createfunction.html

OWASP Foundation. (s. f.). *SQL injection prevention cheat sheet*. https://cheatsheetseries.owasp.org/cheatsheets/SQL_Injection_Prevention_Cheat_Sheet.html

[⬅️ Anterior](../Practica7-4/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-6/README.md)
