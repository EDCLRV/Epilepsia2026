CREATE OR REPLACE VIEW gold.vista_epilepsia_modelado AS
WITH uni AS (
  SELECT DISTINCT ON (clues)
         clues,
         COALESCE(NULLIF(clave_institucion,''),'NA') AS institucion,
         COALESCE(NULLIF(nivel_atencion,''),'NA')    AS nivel_atencion
  FROM plata.cat_clues
  ORDER BY clues, (clave_estatus_operacion = '1') DESC
),
pr AS (
  SELECT id,
         COUNT(*) AS n_procedimientos,
         MAX(CASE WHEN promed = '8703' THEN 1 ELSE 0 END) AS tomografia,
         MAX(CASE WHEN promed = '8891' THEN 1 ELSE 0 END) AS resonancia,
         MAX(CASE WHEN promed = '8914' THEN 1 ELSE 0 END) AS eeg,
         MAX(CASE WHEN promed ~ '^0[12]' THEN 1 ELSE 0 END) AS neurocirugia
  FROM plata.proced_epi_2026
  GROUP BY id
)
SELECT e.id AS id_egreso,
       d.codigo_cie10,
       d.subtipo_epi AS tipo_epilepsia,
       CASE e.cveedad WHEN 5 THEN e.edad WHEN 4 THEN e.edad / 12
                      WHEN 3 THEN 0 WHEN 2 THEN 0 END AS edad,
       CASE e.sexo WHEN 1 THEN 'HOMBRE' WHEN 2 THEN 'MUJER' WHEN 3 THEN 'INTERSEXUAL'
                   WHEN 9 THEN 'SE IGNORA' ELSE 'NO ESPECIFICADO' END AS sexo,
       CASE WHEN e.motegre = 5 THEN 1 ELSE 0 END AS defuncion,
       e.dias_esta,
       e.vez,
       e.entidad,
       COALESCE(u.institucion,'NA')    AS institucion,
       COALESCE(u.nivel_atencion,'NA') AS nivel_atencion,
       COALESCE(pr.tomografia,0)       AS tomografia,
       COALESCE(pr.resonancia,0)       AS resonancia,
       COALESCE(pr.eeg,0)              AS eeg,
       COALESCE(pr.neurocirugia,0)     AS neurocirugia,
       COALESCE(pr.n_procedimientos,0) AS n_procedimientos
FROM plata.egresos_epi_2026 e
JOIN gold.dim_diagnostico_epi d ON d.codigo_cie10 = e.afecprin
LEFT JOIN uni u ON u.clues = e.clues
LEFT JOIN pr    ON pr.id = e.id;
