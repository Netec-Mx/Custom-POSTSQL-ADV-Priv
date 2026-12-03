# Práctica 7.6. Diseño de Controles de Seguridad y Cumplimiento

**Netec · PostgreSQL Avanzado · El Salvador**

[⬅️ Anterior](../Practica7-5/README.md) · [Índice](../README.md) · [Siguiente ➡️](../README.md#consolidación-y-ejercicio-integrador)

## Objetivo

Diseñar y evaluar controles técnicos de seguridad y cumplimiento mediante una matriz de riesgos, evidencias reproducibles, cifrado selectivo y verificación de recuperación.

Duración sugerida: 75–90 minutos.

## Flujo de trabajo

```mermaid
flowchart LR
 A[Activos y riesgos] --> B[ISO 27001 y NIST]
 B --> C[Pruebas de controles]
 C --> D[Cifrado y recuperación]
 D --> E[Matriz y mejora continua]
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

Comercial Andina requiere demostrar que los controles de los laboratorios 7.1–7.5 funcionan y que existe una estrategia para proteger los datos almacenados y recuperar el servicio. El objetivo es generar evidencia técnica, no certificar el SGSI ni declarar cumplimiento automático.

| Marco | Aplicación |
|---|---|
| ISO/IEC 27001:2022 | Requisitos del SGSI: alcance, riesgos, objetivos, tratamiento, evaluación y mejora. |
| Anexo A de ISO 27001 | 93 controles de referencia; la organización determina los necesarios mediante tratamiento de riesgos y Declaración de Aplicabilidad (SoA). |
| NIST CSF 2.0 | Govern, Identify, Protect, Detect, Respond, Recover; funciones interdependientes. |
| NIST SP 800-53 Rev. 5 | Catálogo de controles de seguridad y privacidad; seleccionar y adaptar al contexto. |
| Perfil actual / objetivo | Comparar resultados de ciberseguridad actuales y deseados para priorizar brechas. |
| Cifrado en reposo | Protege medios y copias almacenadas; no sustituye autorización ni protege datos ya descifrados. |

Las correspondencias entre marcos y mecanismos PostgreSQL son orientativas; no constituyen equivalencias normativas uno a uno. PostgreSQL 18 no incluye TDE integral en el núcleo. `pgcrypto` cifra campos; el cifrado de volumen, WAL archivado, respaldos y réplicas requiere controles adicionales.

## Tarea 1. Inventario técnico y línea base

```sql
-- Inventariar objetos y controles sin consultar secretos ni datos personales.
SELECT n.nspname,c.relname,c.relkind,c.relrowsecurity,c.relforcerowsecurity
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='lab_c7_integrador' AND c.relkind IN ('r','v','m')
ORDER BY c.relname;
SELECT rolname,rolcanlogin,rolsuper,rolbypassrls FROM pg_roles
WHERE rolname LIKE 'c7_%' ORDER BY rolname;
SELECT extname,extversion FROM pg_extension WHERE extname IN ('pgaudit','pgcrypto');
SELECT name,setting,pending_restart FROM pg_settings
WHERE name IN ('ssl','ssl_min_protocol_version','password_encryption','shared_preload_libraries','pgaudit.log');
-- Confirmar que las pruebas de escritura anteriores no alteraron la copia.
SELECT region,count(*) AS pedidos,sum(total) AS importe
FROM lab_c7_integrador.pedidos GROUP BY region ORDER BY region;
```

El inventario no prueba por sí solo que un control funcione: `ssl=on` no demuestra que todas las conexiones exijan TLS, ni `relrowsecurity=true` demuestra aislamiento efectivo. Recuperar las pruebas positivas y negativas de cada práctica.

## Tarea 2. Construir una matriz de riesgos y controles

```sql
-- Matriz didáctica: solo el administrador tiene acceso inicial.
CREATE TABLE lab_c7_integrador.controles (
    codigo text PRIMARY KEY,
    activo text NOT NULL,
    riesgo text NOT NULL,
    control_tecnico text NOT NULL,
    iso_anexo_a text NOT NULL,
    nist_csf text NOT NULL,
    nist_800_53 text NOT NULL,
    responsable text NOT NULL,
    estado text NOT NULL DEFAULT 'PENDIENTE'
      CHECK (estado IN ('PENDIENTE','VERIFICADO','PARCIAL','NO_CONFORME')),
    evidencia text,
    fecha_revision timestamptz,
    CHECK (estado='PENDIENTE' OR (evidencia IS NOT NULL AND fecha_revision IS NOT NULL))
);
-- Los registros describen controles propuestos, no pruebas ya realizadas.
INSERT INTO lab_c7_integrador.controles
(codigo,activo,riesgo,control_tecnico,iso_anexo_a,nist_csf,nist_800_53,responsable)
VALUES
('C7-01','Conexiones','Interceptación o suplantación','TLS verify-full y HBA','A.8.20; A.8.24','Protect','SC-8; SC-13','DBA / Redes'),
('C7-02','Pedidos y clientes','Acceso entre regiones','RLS y pruebas por rol','A.5.15; A.8.3','Protect','AC-3','DBA / Negocio'),
('C7-03','Registros','Actividad sin trazabilidad','pgAudit y protección de logs','A.8.15; A.8.16','Detect','AU-2; AU-9','Seguridad / DBA'),
('C7-04','Rutinas y roles','Escalamiento de privilegios','Mínimo privilegio y DEFINER seguro','A.8.2; A.5.18','Protect','AC-6','DBA'),
('C7-05','Consultas dinámicas','Inyección SQL','USING, listas permitidas y pruebas','A.8.28; A.8.29','Protect','SI-10','Desarrollo / QA'),
('C7-06','Datos y copias','Exposición de medios','Cifrado selectivo, volumen y claves','A.8.24','Protect','SC-28','Infraestructura / Seguridad'),
('C7-07','Disponibilidad','Pérdida de datos','Respaldo cifrado y restauración','A.8.13; A.5.30','Recover','CP-9; CP-10','DBA / Continuidad'),
('C7-08','SGSI','Controles sin revisión o incidentes sin respuesta','Inventario, gestión de incidentes y revisión','A.5.24; A.5.27; A.5.36','Govern / Identify / Respond','CA-7; IR-4; CM-8','Seguridad / Dirección');
SELECT codigo,riesgo,nist_csf,estado FROM lab_c7_integrador.controles ORDER BY codigo;
```

La matriz no es una SoA completa: faltan evaluación formal de riesgos, justificación de controles necesarios/exclusiones, aprobación, alcance y revisión organizacional. No almacenar contraseñas, claves privadas, hashes de contraseñas ni registros sensibles como evidencia.

## Tarea 3. Verificación de controles existentes

```sql
-- Control de configuración: roles técnicos sin privilegios elevados.
SELECT rolname,NOT rolsuper AND NOT rolbypassrls AS sin_bypass
FROM pg_roles WHERE rolname IN ('c7_ventas_norte','c7_ventas_sur','c7_rutinas','c7_reportes');
-- Revisar la delegación sin acceso directo.
SELECT has_table_privilege('c7_reportes','lab_c7_integrador.pedidos','SELECT') AS acceso_directo,
       has_function_privilege('c7_reportes','lab_c7_integrador.resumen_definer(text)','EXECUTE') AS acceso_rutina;
-- Probar aislamiento y parametrización con un rol real de autorización.
SET ROLE c7_ventas_norte;
SELECT count(*) AS filas_ajenas FROM lab_c7_integrador.pedidos WHERE region<>'Norte';
SELECT lab_c7_integrador.contar_pedidos_seguro('region','Sur') AS dinamico_ajeno;
RESET ROLE;
-- Probar delegación autorizada.
SET ROLE c7_reportes;
SELECT * FROM lab_c7_integrador.resumen_definer('Norte');
RESET ROLE;
-- Revisar auditoría base de la sesión (se requiere una conexión nueva tras ALTER DATABASE).
SHOW pgaudit.log;
```

Esperar roles sin bypass, acceso directo `false`, acceso a rutina `true`, cero filas ajenas y resumen correcto. Para C7-01 repetir la prueba TLS positiva y negativa de 7.1; para C7-03 recuperar los eventos reales de 7.3. No marcar un control como verificado solo por observar su configuración.

## Tarea 4. Cifrado selectivo con pgcrypto

Se utiliza únicamente información sintética. La clave aleatoria vive dentro de una sentencia y no se devuelve ni se guarda. Esta demostración no implementa un sistema de gestión de claves ni protege datos reales de administradores del servidor.

```sql
-- Verificar disponibilidad de la extensión; requiere una instalación con OpenSSL.
SELECT name,default_version,installed_version FROM pg_available_extensions WHERE name='pgcrypto';
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;
-- Si ya estaba instalada en otro esquema, usar ese esquema en las llamadas siguientes.
SELECT e.extname,n.nspname FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace
WHERE e.extname='pgcrypto';
-- Demostración AES-256: generar una clave de laboratorio de 32 bytes.
WITH clave AS MATERIALIZED (
    SELECT encode(public.gen_random_bytes(32),'hex') AS k
), cifrado AS MATERIALIZED (
    SELECT k,public.pgp_sym_encrypt('DATO-SINTETICO-C7',k,'cipher-algo=aes256') AS dato
    FROM clave
)
SELECT octet_length(dato) AS bytes_cifrados,
       public.pgp_sym_decrypt(dato,k)='DATO-SINTETICO-C7' AS recuperacion_correcta
FROM cifrado;
-- Hash no reversible: no confundir con cifrado ni usar SHA-256 simple para contraseñas.
SELECT encode(public.digest('DATO-SINTETICO-C7','sha256'),'hex') AS hash_demo;
```

Esperar `recuperacion_correcta=true`. `digest` genera un resumen, no cifra; un hash sin clave no prueba autenticidad frente a un atacante que pueda sustituir dato y hash. `hmac` incorpora una clave. Para contraseñas usar un mecanismo especializado de hashing de contraseñas, no un digest rápido. En producción, gestionar claves fuera del código y de los logs; considerar cifrado del lado cliente si el servidor no debe conocer el texto claro. No guardar la clave junto al dato cifrado.

### Ejercicio adicional: almacenar un campo cifrado

```sql
BEGIN;
-- Tabla temporal de demostración: solo se almacena el resultado cifrado.
CREATE TEMP TABLE c7_demo_cifrado (dato bytea NOT NULL) ON COMMIT DROP;
WITH clave AS MATERIALIZED (
    SELECT encode(public.gen_random_bytes(32),'hex') AS k
), guardado AS (
    INSERT INTO c7_demo_cifrado(dato)
    SELECT public.pgp_sym_encrypt('CLIENTE-SINTETICO',k,'cipher-algo=aes256') FROM clave
    RETURNING dato
)
SELECT public.pgp_sym_decrypt(g.dato,c.k)='CLIENTE-SINTETICO' AS coincide
FROM guardado g CROSS JOIN clave c;
-- La tabla conserva únicamente el ciphertext; no se guarda la clave.
SELECT pg_typeof(dato) AS tipo,octet_length(dato) AS bytes FROM c7_demo_cifrado;
ROLLBACK;
```

Esperar `coincide=true` y tipo `bytea`. La clave efímera no se conserva, por lo que este ejercicio no ofrece recuperación posterior; una aplicación real necesita gestión de claves y procedimientos de recuperación autorizados. El ROLLBACK evita conservar objetos de demostración.

### Evaluar cobertura del cifrado de almacenamiento

```sql
-- Ubicaciones que deben incluirse en el análisis de cifrado.
SHOW data_directory;
SELECT spcname,pg_tablespace_location(oid) AS ubicacion FROM pg_tablespace;
SHOW temp_tablespaces;
SHOW archive_mode;
-- Solo se inspeccionan configuraciones; no imprimir archive_command si contiene secretos.
SELECT count(*) AS replicas_conectadas FROM pg_stat_replication;
```

En el contenedor, `findmnt -T <ruta_real>` permite identificar el montaje de PGDATA si la herramienta está disponible; sustituir el marcador por la ruta observada. El cifrado del host o almacenamiento cloud no puede confirmarse solo desde el contenedor. Solicitar evidencia de infraestructura para PGDATA, WAL, tablespaces, temporales, réplicas y respaldos. No configurar LUKS sobre un volumen activo del laboratorio. C7-06 queda como PARCIAL si solo se verifica pgcrypto.

## Tarea 5. Respaldo cifrado y restauración aislada (extensión práctica)

Realizar si el instructor autoriza espacio adicional y está disponible GnuPG (`gpg`). No modificar la base original. El respaldo se limita al esquema C7; no incluye roles globales, configuración del servidor ni objetos de otros esquemas. No equivale a una estrategia completa de recuperación ante desastres. Los roles del laboratorio ya existen en el mismo clúster; se conservan propietarios y ACL en la restauración.

Salir de psql. Como root, en Bash:

```bash
command -v gpg
# Si no está disponible, solicitar instalación autorizada; no crear copia sin cifrar.
# Crear un directorio privado para el respaldo, fuera de PGDATA.
DIR=$(mktemp -d /root/c7-respaldo-XXXXXX)
chmod 700 "$DIR"
umask 077
set -o pipefail
# pg_dump produce formato custom; GPG cifra el flujo sin crear un dump en claro.
# GPG solicitará una frase de paso mediante su agente; no escribirla en el comando.
runuser -u postgres -- pg_dump -p 5432 -d lab_storage -Fc -n lab_c7_integrador \
  | gpg --symmetric --cipher-algo AES256 --output "$DIR/c7.dump.gpg"
```

Comprobar que el comando terminó con código cero antes de continuar. Si falla, no considerar válido el archivo parcial. No reutilizar la frase de paso de una cuenta. Si el entorno no permite pinentry interactivo, detenerse y coordinar con el instructor; no pasar claves en argumentos de shell.

```bash
# Inspeccionar el catálogo del archivo descifrado en memoria/flujo, sin dump en disco.
gpg --decrypt "$DIR/c7.dump.gpg" | pg_restore -l
```

Para una restauración real, crear una base de verificación nueva y aislada. Ejecutar solo si el nombre no existe. Como administrador en `lab_storage`, fuera de transacciones:

```sql
SELECT datname FROM pg_database WHERE datname='c7_restore_verificacion';
-- Continuar únicamente si la consulta anterior no devuelve filas.
CREATE DATABASE c7_restore_verificacion WITH ALLOW_CONNECTIONS false;
REVOKE CONNECT ON DATABASE c7_restore_verificacion FROM PUBLIC;
ALTER DATABASE c7_restore_verificacion WITH ALLOW_CONNECTIONS true;
```

Salir de psql y volver a Bash. Conservar la variable `DIR` o asignarle la ruta real creada antes.

```bash
# Restaurar en una base diferente, preservando propietarios, ACL y políticas RLS.
# El administrador local postgres puede conectar como superusuario.
gpg --decrypt "$DIR/c7.dump.gpg" | \
  runuser -u postgres -- pg_restore -p 5432 -d c7_restore_verificacion \
    --exit-on-error --single-transaction
# Validar conteos y configuración de RLS en la copia, no en lab_storage.
runuser -u postgres -- psql -X -p 5432 -d c7_restore_verificacion -c \
  "SELECT region,count(*),sum(total) FROM lab_c7_integrador.pedidos GROUP BY region ORDER BY region;"
runuser -u postgres -- psql -X -p 5432 -d c7_restore_verificacion -c \
  "SELECT tablename,policyname FROM pg_policies WHERE schemaname='lab_c7_integrador' ORDER BY 1,2;"
# Verificar también que la rutina delegada funciona con su propietario original.
runuser -u postgres -- psql -X -p 5432 -d c7_restore_verificacion -c \
  "SET ROLE c7_reportes; SELECT * FROM lab_c7_integrador.resumen_definer('Norte'); RESET ROLE;"
```

Comparar los conteos e importes con la línea base de Tarea 1 y registrar duración real de restauración, alcance, fecha de respaldo y resultado. La prueba no acredita RTO/RPO de toda la plataforma; no mide recuperación de WAL ni de clúster completo. Si se omite la restauración, C7-07 permanece PENDIENTE o PARCIAL. Mantener la base de verificación restringida; su eliminación posterior requiere aprobación del instructor. No eliminar `lab_storage` ni datos de capítulos anteriores.

## Tarea 6. Registrar evidencias y priorizar mejoras

La siguiente actualización es un modelo para completar **solo después** de ejecutar y comprobar las pruebas. Sustituir el texto por la evidencia real (identificador, fecha, resultado y ubicación protegida). No ejecutar la actualización si la prueba no fue realizada.

```sql
-- Ejemplo de registro de una prueba RLS realmente superada.
-- Cambiar el texto de evidencia por la referencia real antes de ejecutar.
UPDATE lab_c7_integrador.controles
SET estado='VERIFICADO',
    evidencia='SUSTITUIR: referencia real de pruebas 7.2 y 7.6',
    fecha_revision=clock_timestamp()
WHERE codigo='C7-02';
-- Si solo se verificó pgcrypto y no existe evidencia de cifrado de volumen,
-- registrar PARCIAL y documentar el alcance real, no declarar cumplimiento total.
-- Repetir el patrón para cada control según las pruebas efectivamente realizadas.
SELECT codigo,control_tecnico,estado,responsable,fecha_revision,evidencia
FROM lab_c7_integrador.controles ORDER BY codigo;
SELECT estado,count(*) AS controles FROM lab_c7_integrador.controles GROUP BY estado;
```

Para evitar un registro ficticio, no dejar el marcador `SUSTITUIR` en la matriz final. Si no hay evidencia, mantener PENDIENTE. El porcentaje de controles verificados de esta matriz no representa un porcentaje de certificación ISO ni de cumplimiento NIST.

| Brecha a evaluar | Acción propuesta | Evidencia requerida |
|---|---|---|
| Certificados próximos a vencer | Definir responsable y renovación | Prueba de validación y fecha de vencimiento |
| Logs sin protección externa | Definir retención y envío seguro | Prueba de acceso y conservación |
| Cifrado de volumen no demostrado | Solicitar verificación de infraestructura | Configuración aprobada y cobertura de medios |
| Restauración no probada | Programar ejercicio y medir recuperación | Acta de restauración y comparación de datos |
| Privilegios excesivos | Revisar membresías y ACL | Resultado de pruebas y aprobación |

### Perfil actual y objetivo (ejercicio de gobernanza)

Completar la tabla con los resultados observados y acordar prioridad según impacto, probabilidad y recursos. Los objetivos siguientes son propuestas didácticas, no estados ya alcanzados.

| Función CSF 2.0 | Perfil actual (evidencia real) | Perfil objetivo propuesto | Prioridad / responsable |
|---|---|---|---|
| Govern | | Políticas y responsables aprobados | |
| Identify | | Inventario y riesgos revisados | |
| Protect | | TLS, RLS, permisos y cifrado probados | |
| Detect | | Eventos auditados y registros protegidos | |
| Respond | | Procedimiento de contención y escalamiento probado | |
| Recover | | Restauración verificada y objetivos de recuperación definidos | |

Para cada brecha, definir fecha objetivo, criterio de aceptación y evidencia. Revisar periódicamente la matriz y el perfil; no cerrar hallazgos sin comprobar la eficacia de la acción correctiva.

## Resultado esperado y evidencias

- Inventario de activos y matriz con ocho controles, responsables y referencias normativas.
- Evidencias reales de TLS, RLS, auditoría, mínimo privilegio y SQL dinámico seguro.
- Demostración de cifrado selectivo sin almacenar ni revelar claves de producción.
- Evaluación de cobertura de cifrado de volumen y respaldos, con brechas documentadas.
- Si se ejecutó la tarea opcional, respaldo cifrado y restauración en base independiente, con verificación de datos y permisos.
- Perfil actual, perfil objetivo y plan de mejora con responsables, fechas y criterios de aceptación.

**Reto:** diseñar un escenario de incidente por acceso indebido a pedidos. Relacionar las seis funciones de NIST CSF 2.0 con acciones concretas: gobernar responsabilidades, identificar activos, proteger accesos, detectar eventos, responder y recuperar. No alterar datos reales ni simular incidentes fuera del laboratorio.

**Diagnóstico:** si `pgcrypto` no está disponible, comprobar paquete de contribuciones compatible con PG18 y esquema de instalación; si GPG no está disponible, documentar la tarea como pendiente. Si falla la restauración, revisar código de salida, clave, espacio, roles y dependencias; no intentar restaurar sobre `lab_storage`. Conservar la matriz y evidencias para el cierre del capítulo.

## Referencias bibliográficas (APA 7)

International Organization for Standardization. (2022). *ISO/IEC 27001:2022: Information security, cybersecurity and privacy protection — Information security management systems — Requirements*. https://www.iso.org/standard/27001

International Organization for Standardization. (2022). *ISO/IEC 27002:2022: Information security, cybersecurity and privacy protection — Information security controls*. https://www.iso.org/standard/75652.html

National Institute of Standards and Technology. (2024). *The NIST Cybersecurity Framework (CSF) 2.0* (NIST CSWP 29). https://doi.org/10.6028/NIST.CSWP.29

Joint Task Force. (2020). *Security and privacy controls for information systems and organizations* (NIST SP 800-53 Rev. 5). National Institute of Standards and Technology. https://doi.org/10.6028/NIST.SP.800-53r5

PostgreSQL Global Development Group. (s. f.-a). *Encryption options*. https://www.postgresql.org/docs/18/encryption-options.html

PostgreSQL Global Development Group. (s. f.-b). *pgcrypto*. https://www.postgresql.org/docs/18/pgcrypto.html

PostgreSQL Global Development Group. (s. f.-c). *pg_dump*. https://www.postgresql.org/docs/18/app-pgdump.html

PostgreSQL Global Development Group. (s. f.-d). *pg_restore*. https://www.postgresql.org/docs/18/app-pgrestore.html

[⬅️ Anterior](../Practica7-5/README.md) · [Índice](../README.md) · [Siguiente ➡️](../README.md#consolidación-y-ejercicio-integrador)
