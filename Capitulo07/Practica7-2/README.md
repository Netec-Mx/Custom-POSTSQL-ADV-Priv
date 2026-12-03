# Práctica 7.2. Implementación de Seguridad a Nivel de Fila (RLS)

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica7-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-3/README.md)

## Objetivo

Implementar políticas RLS por región sobre los pedidos y clientes del caso Comercial Andina, verificando lecturas, escrituras y aislamiento de información.

Duración sugerida: 60–75 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Datos capítulo 6] --> B[Copia de trabajo C7]
 B --> C[Roles y GRANT]
 C --> D[Políticas RLS]
 D --> E[Pruebas por región]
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

Los vendedores de Norte y Sur deben consultar únicamente sus clientes y pedidos. La gerencia conservará el reporte global de 6.4; no se concede acceso directo a las vistas originales, pues una vista ordinaria puede usar los permisos de su propietario y una materializada contiene resultados precalculados.

| Concepto | Aplicación |
|---|---|
| RLS | Filtra filas después de exigir los privilegios correspondientes sobre la operación. |
| `USING` | Determina qué filas existentes son visibles o modificables. |
| `WITH CHECK` | Valida el estado nuevo de las filas en INSERT y UPDATE. |
| PERMISSIVE / RESTRICTIVE | OR entre permisivas, AND entre restrictivas; se requiere una permisiva aplicable. |
| FORCE RLS | Aplica también al propietario ordinario; superusuarios y BYPASSRLS siguen exceptuados. |

## Tarea 1. Preparar datos sin modificar capítulos anteriores

```sql
-- Comprobar el origen real antes de copiar.
SELECT c.region, count(*) AS pedidos,
       count(*) FILTER (WHERE p.estado='CONFIRMADO') AS confirmados
FROM lab_c6_integrador.pedidos p
JOIN lab_c6_integrador.clientes c USING (id_cliente)
GROUP BY c.region ORDER BY c.region;
```

En la carga original: 50.000 pedidos por región, 50.000 confirmados en Norte y Occidente, 40.000 en Centro y Sur. Si la carga cambió, utilizar los resultados observados como referencia. La copia conserva identificadores, importes, estados, fechas y región; no duplica JSONB, descripciones ni rangos de entrega porque no son necesarios para los controles de este capítulo. No se modifican las tablas ni vistas originales.

```sql
BEGIN;
CREATE SCHEMA lab_c7_integrador;
-- Solo el propietario administra objetos del esquema de seguridad.
REVOKE ALL ON SCHEMA lab_c7_integrador FROM PUBLIC;
CREATE TABLE lab_c7_integrador.clientes (
    id_cliente integer PRIMARY KEY,
    nombre text NOT NULL,
    region text NOT NULL,
    UNIQUE (id_cliente, region)
);
CREATE TABLE lab_c7_integrador.pedidos (
    id_pedido bigint PRIMARY KEY,
    id_cliente integer NOT NULL,
    region text NOT NULL,
    total numeric(12,2) NOT NULL CHECK (total >= 0),
    estado text NOT NULL,
    fecha date NOT NULL,
    -- Impide asociar un pedido a un cliente de otra región.
    FOREIGN KEY (id_cliente, region)
        REFERENCES lab_c7_integrador.clientes(id_cliente, region)
);
-- Cargar los clientes existentes; conservar sus identificadores.
INSERT INTO lab_c7_integrador.clientes (id_cliente,nombre,region)
SELECT id_cliente,nombre,region FROM lab_c6_integrador.clientes;
-- Derivar la región de la relación comercial original.
INSERT INTO lab_c7_integrador.pedidos (id_pedido,id_cliente,region,total,estado,fecha)
SELECT p.id_pedido,p.id_cliente,c.region,p.total,p.estado,p.fecha
FROM lab_c6_integrador.pedidos p
JOIN lab_c6_integrador.clientes c USING (id_cliente);
-- Índices de apoyo para filtros de región y relaciones entre tablas.
CREATE INDEX c7_clientes_region ON lab_c7_integrador.clientes(region);
CREATE INDEX c7_pedidos_region ON lab_c7_integrador.pedidos(region);
CREATE INDEX c7_pedidos_cliente ON lab_c7_integrador.pedidos(id_cliente,region);
COMMIT;
ANALYZE lab_c7_integrador.clientes;
ANALYZE lab_c7_integrador.pedidos;
-- Comparar con la línea base, antes de las pruebas de escritura.
SELECT count(*) AS clientes FROM lab_c7_integrador.clientes;
SELECT count(*) AS pedidos FROM lab_c7_integrador.pedidos;
SELECT region,count(*) AS pedidos,sum(total) AS importe
FROM lab_c7_integrador.pedidos GROUP BY region ORDER BY region;
```

## Tarea 2. Crear roles y demostrar denegación por defecto

```sql
-- NOLOGIN: roles de autorización, no cuentas de autenticación.
CREATE ROLE c7_ventas_norte NOLOGIN NOSUPERUSER NOBYPASSRLS;
CREATE ROLE c7_ventas_sur NOLOGIN NOSUPERUSER NOBYPASSRLS;
GRANT USAGE ON SCHEMA lab_c7_integrador TO c7_ventas_norte,c7_ventas_sur;
GRANT SELECT ON lab_c7_integrador.clientes TO c7_ventas_norte,c7_ventas_sur;
GRANT SELECT, INSERT ON lab_c7_integrador.pedidos TO c7_ventas_norte,c7_ventas_sur;
-- Solo se permite modificar el importe y el estado, no la región ni el cliente.
GRANT UPDATE(total,estado) ON lab_c7_integrador.pedidos TO c7_ventas_norte,c7_ventas_sur;
-- No conceder DELETE: RLS no reemplaza los privilegios de tabla.
ALTER TABLE lab_c7_integrador.clientes ENABLE ROW LEVEL SECURITY;
ALTER TABLE lab_c7_integrador.pedidos ENABLE ROW LEVEL SECURITY;
-- Todavía no existen políticas: los roles ordinarios no ven filas.
SET ROLE c7_ventas_norte;
SELECT current_user,session_user;
SELECT count(*) AS visibles FROM lab_c7_integrador.pedidos; -- 0
RESET ROLE;
```

## Tarea 3. Políticas regionales

```sql
-- Clientes: acceso de lectura exclusivamente por región.
CREATE POLICY c7_clientes_norte ON lab_c7_integrador.clientes
  FOR SELECT TO c7_ventas_norte USING (region='Norte');
CREATE POLICY c7_clientes_sur ON lab_c7_integrador.clientes
  FOR SELECT TO c7_ventas_sur USING (region='Sur');
-- Pedidos: FOR ALL cubre las operaciones, pero GRANT sigue limitándolas.
CREATE POLICY c7_pedidos_norte ON lab_c7_integrador.pedidos
  FOR ALL TO c7_ventas_norte
  USING (region='Norte') WITH CHECK (region='Norte');
CREATE POLICY c7_pedidos_sur ON lab_c7_integrador.pedidos
  FOR ALL TO c7_ventas_sur
  USING (region='Sur') WITH CHECK (region='Sur');
-- Aplicar RLS también al propietario ordinario; postgres sigue siendo superusuario.
ALTER TABLE lab_c7_integrador.clientes FORCE ROW LEVEL SECURITY;
ALTER TABLE lab_c7_integrador.pedidos FORCE ROW LEVEL SECURITY;
-- Inventario de políticas y expresiones.
SELECT tablename,policyname,permissive,roles,cmd,qual,with_check
FROM pg_policies WHERE schemaname='lab_c7_integrador'
ORDER BY tablename,policyname;
```

Las políticas se basan en roles reales, no en una variable de sesión que el usuario pueda cambiar libremente. No conceder a una misma cuenta membresías Norte y Sur salvo autorización explícita: las políticas permisivas podrían ampliar su visibilidad.

## Tarea 4. Validar lecturas y reportes con el rol efectivo

```sql
SET ROLE c7_ventas_norte;
SELECT region,count(*) AS clientes FROM lab_c7_integrador.clientes GROUP BY region;
SELECT region,count(*) AS pedidos FROM lab_c7_integrador.pedidos GROUP BY region;
-- No debe mostrar filas de Sur.
SELECT count(*) AS filas_sur FROM lab_c7_integrador.pedidos WHERE region='Sur';
-- Reutilizar CTE y ventanas de 6.4 sobre la copia protegida.
WITH mensual AS (
    SELECT region,date_trunc('month',fecha)::date AS mes,sum(total) AS importe
    FROM lab_c7_integrador.pedidos WHERE estado='CONFIRMADO' GROUP BY 1,2
)
SELECT region,mes,importe,
       sum(importe) OVER (PARTITION BY region ORDER BY mes
          ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS acumulado
FROM mensual ORDER BY mes;
RESET ROLE;
SET ROLE c7_ventas_sur;
SELECT region,count(*) AS pedidos FROM lab_c7_integrador.pedidos GROUP BY region;
SELECT count(*) AS filas_norte FROM lab_c7_integrador.pedidos WHERE region='Norte';
RESET ROLE;
```

Esperar una región por rol, 2.500 clientes y 50.000 pedidos en la carga original, y cero filas de la región ajena. El reporte Norte debe coincidir con la agregación Norte de 6.4; el ranking global original no se reproduce desde una sola región.

## Tarea 5. Pruebas de escritura sin conservar cambios

Los identificadores negativos se reservan para pruebas. Se utiliza el cliente 1 (Norte) y el 2 (Sur) de la carga original; verificar primero sus regiones como administrador. Los cambios válidos se revierten con ROLLBACK.

```sql
SELECT id_cliente,region FROM lab_c7_integrador.clientes WHERE id_cliente IN (1,2);
BEGIN;
SET LOCAL ROLE c7_ventas_norte;
-- Inserción autorizada: el cliente y el pedido pertenecen a Norte.
INSERT INTO lab_c7_integrador.pedidos
(id_pedido,id_cliente,region,total,estado,fecha)
VALUES (-701,1,'Norte',15000,'PENDIENTE',DATE '2025-06-01');
-- Actualización autorizada sobre la fila propia.
UPDATE lab_c7_integrador.pedidos SET total=16000 WHERE id_pedido=-701;
-- Intento de actualizar una fila de otra región: cero filas afectadas.
UPDATE lab_c7_integrador.pedidos SET total=0 WHERE id_pedido=2;
-- El bloque captura únicamente el error esperado y mantiene la transacción utilizable.
DO $$
BEGIN
    BEGIN
        INSERT INTO lab_c7_integrador.pedidos
        (id_pedido,id_cliente,region,total,estado,fecha)
        VALUES (-702,2,'Sur',15000,'PENDIENTE',DATE '2025-06-01');
        RAISE EXCEPTION 'FALLO: se permitió una inserción fuera de Norte';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: inserción rechazada por RLS (42501)';
    END;
    BEGIN
        DELETE FROM lab_c7_integrador.pedidos WHERE id_pedido=-701;
        RAISE EXCEPTION 'FALLO: DELETE no debía estar permitido';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: DELETE rechazado por falta de GRANT';
    END;
END $$;
SELECT id_pedido,region,total FROM lab_c7_integrador.pedidos WHERE id_pedido=-701;
ROLLBACK;
-- Confirmar que no quedaron datos de prueba.
SELECT count(*) FROM lab_c7_integrador.pedidos WHERE id_pedido IN (-701,-702); -- 0
```

## Tarea 6. Política restrictiva temporal y rendimiento

```sql
BEGIN;
-- Para Norte, exigir adicionalmente que las filas consultadas estén confirmadas.
CREATE POLICY c7_demo_confirmados ON lab_c7_integrador.pedidos
  AS RESTRICTIVE FOR SELECT TO c7_ventas_norte USING (estado='CONFIRMADO');
SET LOCAL ROLE c7_ventas_norte;
SELECT estado,count(*) FROM lab_c7_integrador.pedidos GROUP BY estado;
EXPLAIN (ANALYZE,BUFFERS)
SELECT count(*) FROM lab_c7_integrador.pedidos WHERE estado='CONFIRMADO';
ROLLBACK; -- Elimina solo la política temporal creada en esta transacción.
```

En la carga original todos los pedidos Norte son confirmados. Para observar una reducción, repetir el ejercicio con `c7_ventas_sur` en una nueva transacción: se esperan 40.000 confirmados frente a 50.000 totales. No prometer un tipo de plan o mejora de tiempo: depende de estadísticas y selectividad.

### Reto opcional: verificar RLS desde una conexión TLS real

Si 7.1 está activa, el administrador puede delegar temporalmente Norte al rol de conexión. PostgreSQL 18 permite controlar la herencia y el cambio de rol por membresía. Ejecutar la concesión en autocommit y mantener la sesión administrativa abierta para revocarla después.

```sql
-- La cuenta no hereda automáticamente los privilegios; debe usar SET ROLE.
GRANT c7_ventas_norte TO c7_conexion WITH INHERIT FALSE, SET TRUE;
```

Desde Bash, dentro del contenedor:

```bash
psql -X -W "host=localhost hostaddr=127.0.0.1 port=5432 dbname=lab_storage user=c7_conexion sslmode=verify-full gssencmode=disable sslrootcert=/etc/postgresql/18/main/c7-tls/ca.crt"
```

En esa nueva sesión psql:

```sql
SELECT current_user,session_user;
SET ROLE c7_ventas_norte;
SELECT current_user,session_user;
SELECT region,count(*) FROM lab_c7_integrador.pedidos GROUP BY region;
SELECT ssl,version FROM pg_stat_ssl WHERE pid=pg_backend_pid();
RESET ROLE;
```

Esperar `session_user=c7_conexion`, `current_user=c7_ventas_norte` después del cambio, solo Norte y TLS activo. Cerrar la sesión de prueba con `\q`. Desde la sesión administrativa original, revocar la membresía temporal:

```sql
REVOKE c7_ventas_norte FROM c7_conexion;
```

No revocar mientras la sesión de prueba continúa activa; cerrarla primero. Esta prueba enlaza autenticación, autorización y RLS sin dejar permisos adicionales permanentes.

## Resultado esperado y evidencias

| Control | Resultado esperado | Observado |
|---|---|---|
| RLS sin política | 0 filas | |
| Norte / Sur | Solo región propia | |
| Escritura propia | Permitida | |
| Inserción ajena | SQLSTATE 42501 | |
| UPDATE ajeno | 0 filas | |
| DELETE sin GRANT | SQLSTATE 42501 | |
| Copia tras ROLLBACK | Conteos e importes originales | |

**Reto:** diseñar una política para Centro sin crearla permanentemente; probarla dentro de una transacción y revertir. Explicar por qué no basta `SET ROLE postgres` para probar RLS y por qué no se debe conceder BYPASSRLS a usuarios comerciales.

**Diagnóstico:** `42501` puede indicar ausencia de privilegio o rechazo RLS; distinguir por el mensaje y `has_table_privilege`. `23503` indica cliente/región incompatible; `25P02` exige ROLLBACK. Si se interrumpe una prueba, ejecutar `ROLLBACK` si procede y `RESET ROLE`. Conservar las tablas, índices, roles y políticas permanentes para 7.3.

## Referencias bibliográficas (APA 7)

PostgreSQL Global Development Group. (s. f.-a). *Row security policies*. https://www.postgresql.org/docs/18/ddl-rowsecurity.html

PostgreSQL Global Development Group. (s. f.-b). *CREATE POLICY*. https://www.postgresql.org/docs/18/sql-createpolicy.html

PostgreSQL Global Development Group. (s. f.-c). *Privileges*. https://www.postgresql.org/docs/18/ddl-priv.html

PostgreSQL Global Development Group. (s. f.-d). *SET ROLE*. https://www.postgresql.org/docs/18/sql-set-role.html

[⬅️ Anterior](../Practica7-1/README.md) · [Índice](../README.md) · [Siguiente ➡️](../Practica7-3/README.md)
