-- Ejecutar junto a 05_test.sql en una única transacción psql -1.
SET LOCAL lock_timeout = '3s';
-- Aceptar solo pares de ambiente y esquema autorizados (negativa aislada incluida).
SELECT 1 / (CASE :'ambiente'
 WHEN 'DEV' THEN :'destino' IN ('lab_c10_dev','lab_c10_ci_negativa')
 WHEN 'QA' THEN :'destino'='lab_c10_qa' AND EXISTS (
 SELECT 1 FROM lab_c10_devops.despliegues WHERE ambiente='DEV' AND version='1.0.0')
 WHEN 'PROD' THEN :'destino'='lab_c10_prod' AND EXISTS (
 SELECT 1 FROM lab_c10_devops.despliegues WHERE ambiente='QA' AND version='1.0.0')
 ELSE false END)::int AS orden_ok;
CREATE SCHEMA IF NOT EXISTS :"destino";
CREATE TABLE IF NOT EXISTS :"destino".version_app (
 version text PRIMARY KEY, aplicado_en timestamptz NOT NULL DEFAULT now()
);
INSERT INTO :"destino".version_app(version) VALUES ('1.0.0') ON CONFLICT DO NOTHING;
