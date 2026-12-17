-- Verificar la versión y su ambiente antes de registrar la promoción.
SELECT 1 / (COUNT(*)=1)::int AS prueba_version
FROM :"destino".version_app WHERE version='1.0.0';
SELECT 1 / (:'destino' = 'lab_c10_' || lower(:'ambiente'))::int AS prueba_destino;
INSERT INTO lab_c10_devops.despliegues(ambiente,version)
VALUES (:'ambiente','1.0.0') ON CONFLICT DO NOTHING;
