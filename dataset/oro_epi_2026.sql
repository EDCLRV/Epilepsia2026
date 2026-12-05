-- =====================================================================
-- CAPA ORO - Modelo estrella epi 2026   (plata -> gold)   v3
-- Base: epi_sql | Usuario: estudiante | Contenedor: postgres-epi
-- Ejecucion: bash script/ejecutar_oro.sh  (carga antes plata.cat_clues)
-- Requiere: plata.egresos_epi_2026, plata.afec_epi_2026, plata.proced_epi_2026,
--           plata.cat_entidad y plata.cat_clues.
-- Cada ejecucion DESTRUYE y recrea el esquema gold.
--
-- Decisiones de negocio (revisar):
--  D1. Diagnostico del hecho = AFECPRIN (afeccion principal).
síndrome de Landau–Kleffner (F80.3)
--  D2. subtipo_epi: Definidas en el catalogo CAT_CIE_10_2021.CSV
| Clave | Nombre en el catálogo                                                                                                                |
| ----- | ------------------------------------------------------------------------------------------------------------------------------------ |
| G40   | EPILEPSIA                                                                                                                            |
| G400  | Epilepsia y síndromes epilépticos idiopáticos relacionados con localizaciones focales (parciales) y con ataques de inicio localizado |
| G401  | Epilepsia y síndromes epilépticos sintomáticos relacionados con localizaciones focales (parciales) y con ataques parciales simples   |
| G402  | Lo mismo, con ataques parciales complejos                                                                                            |
| G403  | Epilepsia y síndromes epilépticos idiopáticos generalizados                                                                          |
| G404  | Otras epilepsias y síndromes epilépticos generalizados                                                                               |
| G405  | Síndromes epilépticos especiales                                                                                                     |
| G406  | Ataques de gran mal no especificados, con o sin pequeño mal                                                                          |
| G407  | Pequeño mal no especificado, sin ataque de gran mal                                                                                  |
| G408  | Otras epilepsias                                                                                                                     |
| G409  | Epilepsia tipo no especificado                                                                                                       |
| G41   | Estado de mal epiléptico                                                                                                             |
| G410  | Estado de gran mal epiléptico                                                                                                        |
| G411  | Estado de pequeño mal epiléptico                                                                                                     |
| G412  | Estado de mal epiléptico parcial complejo                                                                                            |
| G418  | Otros estados epilépticos                                                                                                            |
| G419  | Estado de mal epiléptico de tipo no especificado                                                                                     |


--  D3. total_comorbilidades = afecciones secundarias DISTINTAS, sin contar I60-I69.
--  D4. edad en anios cumplidos segun CVEEDAD (5 anios; 4 meses/12; 3 dias y 2 horas = 0;
--      9 no especificado = NULL). edad 999 ya viene NULL desde plata.
--  D5. sexo: 1 HOMBRE, 2 MUJER, 3 INTERSEXUAL, 0 NO ESPECIFICADO, 9 SE IGNORA (CATSEXO).
--  D6. es_defuncion = MOTEGRE 5 (Defuncion). es_estancia_prolongada = dias_estancia > 7.
--  D7. dia_semana = ISODOW (1 lunes ... 7 domingo); fin de semana = sabado y domingo.
--  D8. Unidad medica (CATCLUES): institucion, entidad, municipio, nombre_unidad,
--      nivel_atencion y tipo_establecimiento salen del catalogo. Si el catalogo repite un
--      CLUES se conserva el registro 'EN OPERACION'. Si un CLUES no esta en el catalogo,
--      institucion y entidad se infieren del propio CLUES (3 letras y prefijo de 2 letras)
--      y el resto queda 'n/a'.
--  D9 con los grupos de edad de 10 años y la derechohabiencia según el catálogo.
-- =====================================================================

DO $$
BEGIN
  IF to_regclass('plata.egresos_epi_2026') IS NULL
  OR to_regclass('plata.afec_epi_2026') IS NULL
  OR to_regclass('plata.proced_epi_2026') IS NULL
  OR to_regclass('plata.cat_entidad') IS NULL
  OR to_regclass('plata.cat_clues') IS NULL THEN
    RAISE EXCEPTION 'Faltan tablas de plata o plata.cat_clues; ejecuta primero ejecutar_plata.sh y la carga de CATCLUES';
  END IF;
END $$;

BEGIN;

DROP SCHEMA IF EXISTS gold CASCADE;
CREATE SCHEMA gold;

-- 1. Dimension Tipo de epi
CREATE TABLE gold.dim_diagnostico_epi (
    sk_diagnostico SERIAL PRIMARY KEY,
    codigo_cie10 VARCHAR(10) UNIQUE,
    descripcion VARCHAR(255),
    subtipo_epi VARCHAR(50)
);

-- 2. Dimension Tiempo
CREATE TABLE gold.dim_tiempo (
    sk_tiempo INTEGER PRIMARY KEY,
    fecha DATE,
    anio INT,
    mes INT,
    dia_semana INT,
    es_fin_semana BOOLEAN
);

-- 3. Dimension Unidad Medica
CREATE TABLE gold.dim_unidad_medica (
    sk_unidad SERIAL PRIMARY KEY,
    clues VARCHAR(20) UNIQUE,
    institucion VARCHAR(100),
    entidad VARCHAR(100),
    municipio VARCHAR(100),
    nombre_unidad VARCHAR(255),
    nivel_atencion VARCHAR(100),
    tipo_establecimiento VARCHAR(100)
);
-- 3b. Dimension Paciente (perfil, no persona: no hay identificador de paciente)
CREATE TABLE gold.dim_paciente (
    sk_paciente SERIAL PRIMARY KEY,
    sexo VARCHAR(20),
    grupo_edad VARCHAR(20),
    derhab VARCHAR(3),
    indigena SMALLINT,
    habla_lengua SMALLINT,
    estado_conyugal_key SMALLINT,
    UNIQUE (sexo, grupo_edad, derhab, indigena, habla_lengua, estado_conyugal_key)
);

CREATE TEMP TABLE tmp_perfil ON COMMIT DROP AS
SELECT e.id,
       CASE e.sexo WHEN 1 THEN 'HOMBRE' WHEN 2 THEN 'MUJER' WHEN 3 THEN 'INTERSEXUAL'
                   WHEN 9 THEN 'SE IGNORA' ELSE 'NO ESPECIFICADO' END AS sexo,
       CASE WHEN a.edad_anios IS NULL THEN 'No especificado'
            WHEN a.edad_anios < 18 THEN '0-17'
            WHEN a.edad_anios < 40 THEN '18-39'
            WHEN a.edad_anios < 60 THEN '40-59'
            WHEN a.edad_anios < 80 THEN '60-79'
            ELSE '80+' END AS grupo_edad,
       COALESCE(e.derhab,'n/a') AS derhab,
       COALESCE(e.indigena,-1) AS indigena,
       COALESCE(e.habla_lengua,-1) AS habla_lengua,
       COALESCE(e.estado_conyugal_key,-1) AS estado_conyugal_key
FROM plata.egresos_epi_2026 e
CROSS JOIN LATERAL (SELECT CASE e.cveedad WHEN 5 THEN e.edad WHEN 4 THEN e.edad/12
                                          WHEN 3 THEN 0 WHEN 2 THEN 0 END AS edad_anios) a;

INSERT INTO gold.dim_paciente (sexo, grupo_edad, derhab, indigena, habla_lengua, estado_conyugal_key)
SELECT DISTINCT sexo, grupo_edad, derhab, indigena, habla_lengua, estado_conyugal_key
FROM tmp_perfil
ORDER BY 1,2,3,4,5,6;

-- 4. Tabla de Hechos Central
CREATE TABLE gold.fact_hospitalizacion_epi (
    id_hecho SERIAL PRIMARY KEY,
    id_egreso_origen VARCHAR(50),
    sk_diagnostico INT REFERENCES gold.dim_diagnostico_epi(sk_diagnostico),
    sk_tiempo_ingreso INT REFERENCES gold.dim_tiempo(sk_tiempo),
    sk_unidad INT REFERENCES gold.dim_unidad_medica(sk_unidad),
    sk_paciente INT REFERENCES gold.dim_paciente(sk_paciente),
    edad INT,
    sexo VARCHAR(20),
    tiene_hipertension INT,
    tiene_diabetes INT,
    total_comorbilidades INT,
    total_procedimientos INT,
    dias_estancia INT,
    es_estancia_prolongada INT,
    es_defuncion INT
);

-- ---------- Carga de dimensiones ----------
cd /workspaces/Epilepsia2026
cp dataset/oro_epi_2026.sql dataset/oro_epi_2026.sql.bak

python3 - <<'EOF'
p = 'dataset/oro_epi_2026.sql'
s = open(p, encoding='utf-8').read()

NEW_DIM = """INSERT INTO gold.dim_diagnostico_epi (codigo_cie10, descripcion, subtipo_epi)
SELECT x.codigo,
       CASE x.codigo
         WHEN 'G400' THEN 'Epilepsia idiopatica focal, ataques de inicio localizado'
         WHEN 'G401' THEN 'Epilepsia sintomatica focal, ataques parciales simples'
         WHEN 'G402' THEN 'Epilepsia sintomatica focal, ataques parciales complejos'
         WHEN 'G403' THEN 'Epilepsia y sindromes epilepticos generalizados idiopaticos'
         WHEN 'G404' THEN 'Otras epilepsias y sindromes epilepticos generalizados'
         WHEN 'G405' THEN 'Sindromes epilepticos especiales'
         WHEN 'G406' THEN 'Ataques de gran mal, no especificados'
         WHEN 'G407' THEN 'Pequeno mal, no especificado'
         WHEN 'G408' THEN 'Otras epilepsias y sindromes epilepticos'
         WHEN 'G409' THEN 'Epilepsia, tipo no especificado'
         ELSE CASE LEFT(x.codigo,3)
           WHEN 'G41' THEN 'Estado epileptico'
           WHEN 'G43' THEN 'Migrana'
           WHEN 'G44' THEN 'Otros sindromes de cefalea'
           WHEN 'G45' THEN 'Accidentes isquemicos cerebrales transitorios y sindromes afines'
           WHEN 'G46' THEN 'Sindromes vasculares encefalicos en enfermedades cerebrovasculares'
           WHEN 'G47' THEN 'Trastornos del sueno'
           ELSE 'Sin descripcion (categoria fuera de G40-G47)'
         END
       END,
       CASE
         WHEN x.codigo IN ('G400','G401','G402')        THEN 'Epilepsia focal'
         WHEN x.codigo IN ('G403','G404','G406','G407') THEN 'Epilepsia generalizada'
         WHEN x.codigo = 'G405'                         THEN 'Sindromes epilepticos especiales'
         WHEN x.codigo = 'G408'                         THEN 'Otras epilepsias'
         WHEN x.codigo = 'G409'                         THEN 'Epilepsia no especificada'
         WHEN LEFT(x.codigo,3) = 'G41'                  THEN 'Estado epileptico'
         WHEN LEFT(x.codigo,3) = 'G43'                  THEN 'Migrana'
         WHEN LEFT(x.codigo,3) = 'G44'                  THEN 'Cefalea'
         WHEN LEFT(x.codigo,3) = 'G45'                  THEN 'Isquemia cerebral transitoria'
         WHEN LEFT(x.codigo,3) = 'G46'                  THEN 'Sindromes vasculares cerebrales'
         WHEN LEFT(x.codigo,3) = 'G47'                  THEN 'Trastornos del sueno'
         ELSE 'Otro G4'
       END
FROM (SELECT DISTINCT afecprin AS codigo FROM plata.egresos_epi_2026) x
ORDER BY x.codigo;"""

a = s.index("INSERT INTO gold.dim_diagnostico_epi")
b = s.index("ORDER BY x.codigo;", a) + len("ORDER BY x.codigo;")
s = s[:a] + NEW_DIM + s[b:]

old1 = "CASE WHEN e.afecprin ~ '^I6[0-2]' THEN 'HEMORRAGICO' ELSE 'ISQUEMICO' END AS subtipo_epi,"
new1 = ("CASE WHEN e.afecprin ~ '^G40[0-2]' THEN 'FOCAL' "
        "WHEN e.afecprin ~ '^G40[3467]' THEN 'GENERALIZADA' "
        "WHEN e.afecprin ~ '^G405' THEN 'SINDROMES ESPECIALES' "
        "WHEN e.afecprin ~ '^G408' THEN 'OTRAS EPILEPSIAS' "
        "WHEN e.afecprin ~ '^G409' THEN 'NO ESPECIFICADA' "
        "ELSE 'OTRO G4' END AS subtipo_epi,")
old2 = "WHERE e.afecprin ~ '^I6[0-3]' AND e.motegre <> 5"
new2 = "WHERE e.afecprin ~ '^G4' AND e.motegre <> 5"
for o, n in ((old1, new1), (old2, new2)):
    assert s.count(o) == 1, o
    s = s.replace(o, n)

c1 = s.index("--  D2.")
c2 = s.index("--  D3.")
s = s[:c1] + ("--  D2. subtipo_epi (CIE-10 G4xx): G400-G402 Focal | G403,G404,G406,G407 Generalizada\n"
              "--      | G405 Sindromes especiales | G408 Otras | G409 No especificada\n"
              "--      | G41 Estado epileptico | G43 Migrana | G44 Cefalea | G45 AIT | G46 Sind. vasculares | G47 Sueno\n") + s[c2:]
s = s.replace("sin contar I60-I69", "sin contar G40-G47")
open(p, 'w', encoding='utf-8', newline='\n').write(s)
EOF


INSERT INTO gold.dim_tiempo (sk_tiempo, fecha, anio, mes, dia_semana, es_fin_semana)
SELECT TO_CHAR(d,'YYYYMMDD')::int,
       d,
       EXTRACT(YEAR FROM d)::int,
       EXTRACT(MONTH FROM d)::int,
       EXTRACT(ISODOW FROM d)::int,
       EXTRACT(ISODOW FROM d)::int >= 6
FROM (
  SELECT g.d::date AS d
  FROM generate_series(
         (SELECT MIN(ingre) FROM plata.egresos_epi_2026)::timestamp,
         (SELECT MAX(ingre) FROM plata.egresos_epi_2026)::timestamp,
         INTERVAL '1 day') AS g(d)
) s;

INSERT INTO gold.dim_unidad_medica
    (clues, institucion, entidad, municipio, nombre_unidad, nivel_atencion, tipo_establecimiento)
SELECT c.clues,
       COALESCE(NULLIF(BTRIM(k.nombre_institucion),''), ins.nombre, SUBSTRING(c.clues FROM 3 FOR 3)),
       COALESCE(NULLIF(BTRIM(k.nombre_entidad),''), en.descrip, 'n/a'),
       COALESCE(NULLIF(BTRIM(k.nombre_municipio),''), 'n/a'),
       COALESCE(NULLIF(BTRIM(k.nombre_unidad),''), 'n/a'),
       COALESCE(NULLIF(BTRIM(k.nivel_atencion),''), 'n/a'),
       COALESCE(NULLIF(BTRIM(k.nombre_tipo_establecim),''), 'n/a')
FROM (SELECT DISTINCT clues FROM plata.egresos_epi_2026) c
LEFT JOIN (
    SELECT DISTINCT ON (UPPER(BTRIM(clues))) UPPER(BTRIM(clues)) AS clues_k, *
    FROM plata.cat_clues
    ORDER BY UPPER(BTRIM(clues)),
             COALESCE(nombre_estatus_operacion = 'EN OPERACION', false) DESC,
             clues_anterior
) k ON k.clues_k = c.clues
LEFT JOIN (VALUES
  ('AS','01'),('BC','02'),('BS','03'),('CC','04'),('CL','05'),('CM','06'),('CS','07'),('CH','08'),
  ('DF','09'),('DG','10'),('GT','11'),('GR','12'),('HG','13'),('JC','14'),('MC','15'),('MN','16'),
  ('MS','17'),('NT','18'),('NL','19'),('OC','20'),('PL','21'),('QT','22'),('QR','23'),('SP','24'),
  ('SL','25'),('SR','26'),('TC','27'),('TS','28'),('TL','29'),('VZ','30'),('YN','31'),('ZS','32')
) AS m(pref, edo) ON m.pref = LEFT(c.clues,2)
LEFT JOIN plata.cat_entidad en ON en.edo = m.edo
LEFT JOIN (VALUES
  ('IMB','SERVICIOS DE SALUD IMSS BIENESTAR'),('SSA','SECRETARIA DE SALUD'),
  ('IMS','INSTITUTO MEXICANO DEL SEGURO SOCIAL'),('SME','SERVICIOS MEDICOS ESTATALES'),
  ('SMM','SERVICIOS MEDICOS MUNICIPALES')
) AS ins(cod, nombre) ON ins.cod = SUBSTRING(c.clues FROM 3 FOR 3)
ORDER BY c.clues;

-- ---------- Carga de hechos ----------
INSERT INTO gold.fact_hospitalizacion_epi (
    id_egreso_origen, sk_diagnostico, sk_tiempo_ingreso, sk_unidad, sk_paciente,
    edad, sexo, tiene_hipertension, tiene_diabetes, total_comorbilidades,
    total_procedimientos, dias_estancia, es_estancia_prolongada, es_defuncion)
SELECT e.id::text,
       d.sk_diagnostico,
       t.sk_tiempo,
       u.sk_unidad,
       dp.sk_paciente,

       CASE e.cveedad WHEN 5 THEN e.edad
                      WHEN 4 THEN e.edad / 12
                      WHEN 3 THEN 0
                      WHEN 2 THEN 0
                      ELSE NULL END,
       CASE e.sexo WHEN 1 THEN 'HOMBRE' WHEN 2 THEN 'MUJER' WHEN 3 THEN 'INTERSEXUAL'
                   WHEN 0 THEN 'NO ESPECIFICADO' WHEN 9 THEN 'SE IGNORA'
                   ELSE 'NO ESPECIFICADO' END,
       COALESCE(c.ht,0),
       COALESCE(c.dm,0),
       COALESCE(c.comorb,0),
       COALESCE(p.n_proc,0),
       e.dias_esta,
       CASE WHEN e.dias_esta > 7 THEN 1 ELSE 0 END,
       CASE WHEN e.motegre = 5 THEN 1 ELSE 0 END
FROM plata.egresos_epi_2026 e
JOIN gold.dim_diagnostico_epi d ON d.codigo_cie10 = e.afecprin
JOIN gold.dim_tiempo t          ON t.sk_tiempo = TO_CHAR(e.ingre,'YYYYMMDD')::int
JOIN gold.dim_unidad_medica u   ON u.clues = e.clues
JOIN tmp_perfil tp              ON tp.id = e.id
JOIN gold.dim_paciente dp       ON dp.sexo = tp.sexo
                               AND dp.grupo_edad = tp.grupo_edad
                               AND dp.derhab = tp.derhab
                               AND dp.indigena = tp.indigena
                               AND dp.habla_lengua = tp.habla_lengua
                               AND dp.estado_conyugal_key = tp.estado_conyugal_key


LEFT JOIN (
    SELECT id,
           MAX(CASE WHEN LEFT(afec,3) IN ('I10','I11','I12','I13','I15') THEN 1 ELSE 0 END) AS ht,
           MAX(CASE WHEN LEFT(afec,3) IN ('E10','E11','E12','E13','E14') THEN 1 ELSE 0 END) AS dm,
           COUNT(DISTINCT CASE WHEN LEFT(afec,2) = 'I6' THEN NULL ELSE afec END) AS comorb
    FROM plata.afec_epi_2026
    GROUP BY id
) c ON c.id = e.id
LEFT JOIN (
    SELECT id, COUNT(*) AS n_proc FROM plata.proced_epi_2026 GROUP BY id
) p ON p.id = e.id
ORDER BY e.id;

-- Validacion: no se debe perder ningun egreso
DO $$
DECLARE n_plata BIGINT; n_gold BIGINT;
BEGIN
  SELECT COUNT(*) INTO n_plata FROM plata.egresos_epi_2026;
  SELECT COUNT(*) INTO n_gold  FROM gold.fact_hospitalizacion_epi;
  IF n_plata <> n_gold THEN
    RAISE EXCEPTION 'Egresos en plata (%) distinto de hechos en gold (%)', n_plata, n_gold;
  END IF;
END $$;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM gold.fact_hospitalizacion_epi WHERE sk_paciente IS NULL) THEN
    RAISE EXCEPTION 'Hay hechos sin sk_paciente';
  END IF;
END $$;
CREATE INDEX ix_fact_dx     ON gold.fact_hospitalizacion_epi (sk_diagnostico);
CREATE INDEX ix_fact_tiempo ON gold.fact_hospitalizacion_epi (sk_tiempo_ingreso);
CREATE INDEX ix_fact_unidad ON gold.fact_hospitalizacion_epi (sk_unidad);
CREATE INDEX ix_fact_paciente ON gold.fact_hospitalizacion_epi (sk_paciente);

-- 5. Vista de sobrevivientes para modelado
CREATE VIEW gold.vista_sobrevivientes_epi AS
WITH base AS (
  SELECT e.id, e.clues,
         CASE WHEN e.afecprin ~ '^I6[0-2]' THEN 'HEMORRAGICO' ELSE 'ISQUEMICO' END AS subtipo_epi,
         CASE e.cveedad WHEN 5 THEN e.edad WHEN 4 THEN e.edad / 12 ELSE 0 END AS edad,
         e.sexo, e.dias_esta, e.derhab, e.indigena, e.habla_lengua,
         e.estado_conyugal_key, e.tipserv, e.servicioingre, e.entidad, e.vez, e.infec
  FROM plata.egresos_epi_2026 e
  WHERE e.afecprin ~ '^I6[0-3]' AND e.motegre <> 5
),
uni AS (
  SELECT DISTINCT ON (clues)
         clues,
         COALESCE(NULLIF(clave_institucion,''),'NA')      AS institucion,
         COALESCE(NULLIF(nivel_atencion,''),'NA')         AS nivel_atencion,
         COALESCE(NULLIF(nombre_tipo_establecim,''),'NA') AS tipo_establecimiento
  FROM plata.cat_clues
  ORDER BY clues, (clave_estatus_operacion = '1') DESC
),
com AS (
  SELECT id,
    bool_or(afec ~ '^I1[0-5]') AS hipertension,
    bool_or(afec ~ '^E1[0-4]') AS diabetes,
    bool_or(afec ~ '^E78')     AS dislipidemia,
    bool_or(afec ~ '^I48')     AS fib_auricular,
    bool_or(afec ~ '^I2[0-5]') AS cardiopatia_isq,
    bool_or(afec ~ '^N1[7-9]') AS enf_renal,
    bool_or(afec ~ '^E66')     AS obesidad,
    bool_or(afec ~ '^J1[2-8]') AS neumonia,
    COUNT(DISTINCT afec)       AS n_afecciones
  FROM plata.afec_epi_2026 GROUP BY id
),
pro AS (
  SELECT id,
    bool_or(promed IN ('8703','8704','8838'))        AS tomografia,
    bool_or(promed IN ('8891','8897'))               AS resonancia,
    bool_or(promed IN ('8841','8871','8873'))        AS angio_eco,
    bool_or(promed = '9910')                         AS trombolisis,
    bool_or(promed ~ '^0[12]')                       AS neurocirugia,
    bool_or(promed IN ('9604','9670','9671','9672')) AS soporte_vent,
    COUNT(*)                                         AS n_procedimientos
  FROM plata.proced_epi_2026 GROUP BY id
)
SELECT b.id, b.subtipo_epi, b.edad, b.sexo, b.dias_esta, b.derhab, b.indigena, b.habla_lengua,
       b.estado_conyugal_key, b.tipserv, b.servicioingre, b.entidad, b.vez, b.infec,
       COALESCE(u.institucion,'NA')          AS institucion,
       COALESCE(u.nivel_atencion,'NA')       AS nivel_atencion,
       COALESCE(u.tipo_establecimiento,'NA') AS tipo_establecimiento,
       COALESCE(c.hipertension,false)::int   AS hipertension,
       COALESCE(c.diabetes,false)::int       AS diabetes,
       COALESCE(c.dislipidemia,false)::int   AS dislipidemia,
       COALESCE(c.fib_auricular,false)::int  AS fib_auricular,
       COALESCE(c.cardiopatia_isq,false)::int AS cardiopatia_isq,
       COALESCE(c.enf_renal,false)::int      AS enf_renal,
       COALESCE(c.obesidad,false)::int       AS obesidad,
       COALESCE(c.neumonia,false)::int       AS neumonia,
       COALESCE(c.n_afecciones,0)            AS n_afecciones,
       COALESCE(p.tomografia,false)::int     AS tomografia,
       COALESCE(p.resonancia,false)::int     AS resonancia,
       COALESCE(p.angio_eco,false)::int      AS angio_eco,
       COALESCE(p.trombolisis,false)::int    AS trombolisis,
       COALESCE(p.neurocirugia,false)::int   AS neurocirugia,
       COALESCE(p.soporte_vent,false)::int   AS soporte_vent,
       COALESCE(p.n_procedimientos,0)        AS n_procedimientos
FROM base b
LEFT JOIN uni u ON u.clues = b.clues
LEFT JOIN com c ON c.id = b.id
LEFT JOIN pro p ON p.id = b.id;

COMMIT;
-- ---------- Resumen de verificacion ----------
SELECT 'dim_diagnostico_epi' AS tabla, COUNT(*) AS filas FROM gold.dim_diagnostico_epi
UNION ALL SELECT 'dim_tiempo',            COUNT(*) FROM gold.dim_tiempo
UNION ALL SELECT 'dim_unidad_medica',     COUNT(*) FROM gold.dim_unidad_medica
UNION ALL SELECT 'dim_paciente',          COUNT(*) FROM gold.dim_paciente
UNION ALL SELECT 'fact_hospitalizacion',  COUNT(*) FROM gold.fact_hospitalizacion_epi
UNION ALL SELECT 'vista_sobrevivientes',  COUNT(*) FROM gold.vista_sobrevivientes_epi;

SELECT d.subtipo_epi, COUNT(*) AS egresos,
       ROUND(100.0*AVG(f.es_defuncion),1)           AS pct_defuncion,
       ROUND(100.0*AVG(f.es_estancia_prolongada),1) AS pct_estancia_prolongada,
       ROUND(AVG(f.dias_estancia),1)                AS dias_prom
FROM gold.fact_hospitalizacion_epi f
JOIN gold.dim_diagnostico_epi d ON d.sk_diagnostico = f.sk_diagnostico
GROUP BY d.subtipo_epi ORDER BY egresos DESC;

SELECT SUM(es_defuncion) AS defunciones,
       SUM(es_estancia_prolongada) AS estancias_prolongadas,
       SUM(tiene_hipertension) AS con_hta,
       SUM(tiene_diabetes) AS con_dm,
       COUNT(*) FILTER (WHERE edad IS NULL) AS sin_edad
FROM gold.fact_hospitalizacion_epi;

-- Unidades: cobertura del catalogo CLUES
SELECT COUNT(*) AS unidades,
       COUNT(*) FILTER (WHERE municipio = 'n/a')      AS sin_municipio,
       COUNT(*) FILTER (WHERE nombre_unidad = 'n/a')  AS sin_catalogo
FROM gold.dim_unidad_medica;
SELECT grupo_edad, COUNT(*) AS perfiles FROM gold.dim_paciente GROUP BY 1 ORDER BY 1;
SELECT COUNT(*) AS perfiles_paciente FROM gold.dim_paciente;
SELECT nivel_atencion, COUNT(*) AS unidades FROM gold.dim_unidad_medica GROUP BY 1 ORDER BY 2 DESC;
SELECT tipo_establecimiento, COUNT(*) AS unidades FROM gold.dim_unidad_medica GROUP BY 1 ORDER BY 2 DESC;
