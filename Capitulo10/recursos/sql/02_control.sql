CREATE SCHEMA IF NOT EXISTS lab_c10_devops;
CREATE TABLE IF NOT EXISTS lab_c10_devops.despliegues (
 ambiente text NOT NULL CHECK (ambiente IN ('DEV','QA','PROD')),
 version text NOT NULL,
 aplicado_en timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY (ambiente, version)
);
