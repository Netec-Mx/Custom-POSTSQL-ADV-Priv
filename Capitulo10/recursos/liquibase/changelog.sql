--liquibase formatted sql
--changeset netec:001
CREATE TABLE lab_c10_liquibase.catalogo_estado (
 codigo text PRIMARY KEY, descripcion text NOT NULL
);
--rollback DROP TABLE lab_c10_liquibase.catalogo_estado;
--changeset netec:002
INSERT INTO lab_c10_liquibase.catalogo_estado VALUES ('OK','Aplicado');
--rollback DELETE FROM lab_c10_liquibase.catalogo_estado WHERE codigo='OK';
