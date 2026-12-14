-- Ejecutar sobre el clúster principal, sin modificar datos.
SELECT current_database(), current_setting('server_version'), pg_is_in_recovery();
DO $$ BEGIN
 IF current_database() <> 'lab_storage' OR current_setting('server_version_num')::int / 10000 <> 18 OR pg_is_in_recovery() THEN
  RAISE EXCEPTION 'Se requiere lab_storage en PostgreSQL 18 primario';
 END IF;
 IF to_regclass('lab_c8_dw.fact_pedido') IS NULL AND to_regclass('lab_c8_dw.fact_ventas') IS NULL THEN
  RAISE EXCEPTION 'Completar DW C8 antes de continuar';
 END IF;
END $$;
SELECT to_regclass('lab_c8_dw.fact_pedido') AS oficial,
       to_regclass('lab_c8_dw.fact_ventas') AS simplificado,
       to_regclass('lab_c8_dw.v_frescura') AS frescura,
       to_regclass('lab_c9_monitoreo.v_dashboard') AS monitor;
SHOW ssl;
SHOW shared_preload_libraries;
