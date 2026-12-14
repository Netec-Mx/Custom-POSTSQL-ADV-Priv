-- Opcional: conservar solo vistas existentes y no exponer datos individuales.
DO $$ BEGIN
 IF to_regclass('lab_c8_dw.v_frescura') IS NOT NULL THEN
  EXECUTE 'CREATE OR REPLACE VIEW lab_c10_devops.v_frescura AS SELECT id_carga, publicado_en, fecha_maxima_fuente, fin_carga, ultimo_lote_publicado FROM lab_c8_dw.v_frescura';
  EXECUTE 'GRANT SELECT ON lab_c10_devops.v_frescura TO c10_bi_lector';
 END IF;
 IF to_regclass('lab_c9_monitoreo.v_dashboard') IS NOT NULL AND
    (SELECT count(*) FROM information_schema.columns WHERE table_schema='lab_c9_monitoreo' AND table_name='v_dashboard' AND column_name IN ('conexiones','cache_hit_pct','bloqueos_mutuos','tamanio'))=4 THEN
  EXECUTE 'CREATE OR REPLACE VIEW lab_c10_devops.v_monitor AS SELECT conexiones,cache_hit_pct,bloqueos_mutuos,tamanio FROM lab_c9_monitoreo.v_dashboard';
  EXECUTE 'GRANT SELECT ON lab_c10_devops.v_monitor TO c10_bi_lector';
 END IF;
END $$;
