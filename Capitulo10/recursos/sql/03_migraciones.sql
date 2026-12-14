CREATE OR REPLACE VIEW lab_c10_devops.v_migraciones AS
SELECT 'Liquibase'::text AS herramienta, id::text AS version,
 CASE WHEN exectype IN ('EXECUTED','RERAN') THEN 'OK' ELSE exectype END AS estado,
 dateexecuted::timestamp AS fecha
FROM lab_c10_liquibase.databasechangelog
UNION ALL
SELECT 'Flyway', version::text, CASE WHEN success THEN 'OK' ELSE 'ERROR' END,
 installed_on::timestamp
FROM lab_c10_flyway.flyway_schema_history WHERE version IS NOT NULL;
GRANT SELECT ON lab_c10_devops.v_migraciones TO c10_bi_lector;
