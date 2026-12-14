CREATE SCHEMA IF NOT EXISTS lab_c10_devops;
-- Mantener el contrato periodo/ventas/ingresos para Power BI.
DO $$ BEGIN
 IF to_regclass('lab_c8_dw.fact_pedido') IS NOT NULL THEN
  EXECUTE $v$CREATE OR REPLACE VIEW lab_c10_devops.v_ventas AS
    SELECT date_trunc('month',fecha)::date AS periodo, count(*) AS ventas,
           sum(total)::numeric(18,2) AS ingresos
    FROM lab_c8_dw.fact_pedido WHERE estado='CONFIRMADO' GROUP BY 1$v$;
  RAISE NOTICE 'Origen: fact_pedido, pedidos CONFIRMADO';
 ELSIF to_regclass('lab_c8_dw.fact_ventas') IS NOT NULL THEN
  EXECUTE $v$CREATE OR REPLACE VIEW lab_c10_devops.v_ventas AS
    SELECT date_trunc('month',fecha)::date AS periodo, count(*) AS ventas,
           sum(total)::numeric(18,2) AS ingresos
    FROM lab_c8_dw.fact_ventas GROUP BY 1$v$;
  RAISE NOTICE 'Origen: fact_ventas, todos los registros de la variante corta';
 ELSE RAISE EXCEPTION 'Falta el DW C8'; END IF;
END $$;
SELECT * FROM lab_c10_devops.v_ventas ORDER BY periodo;
