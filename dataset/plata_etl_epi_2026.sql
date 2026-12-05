-- =====================================================================
-- ETL PLATA - Proyecto epi 2026   (bronce -> plata)   v4
-- Base: epi_sql | Usuario: estudiante | Contenedor: postgres-epi
-- Catalogos: dataset/catalogo/ -> /tmp/catalogo/ dentro del contenedor (separador '|')
--   CATENTIDADES.csv (UTF8) y CATCLUES.csv (LATIN1)
-- Ejecucion: bash script/ejecutar_plata.sh
-- Reglas (todas dentro del INSERT ... SELECT, sin UPDATE posterior):
--   1. BTRIM en todo texto; vacio -> n/a (texto), 0 (conteos), NULL (DATE/TIME/medidas)
--   2. Tipos de dato correctos (INTEGER, SMALLINT, NUMERIC, DATE, TIME, VARCHAR)
--   3. Claves con ceros a la izquierda (LPAD): entidad 2, munic 3, loc 4, lengua_indigena 4, promed 4
--   4. entidad: 00/88/99 se CONSERVAN (CATENTIDADES: NO ESPECIFICADO, NO APLICA, SE IGNORA);
--      entidad vacia -> 00
--   5. Centinelas -> 'n/a': munic 999, loc 9999, lengua 8888/9999, causaext 8888, derhab 99/G
--      Centinelas -> NULL: edad/peso/talla 999, tiempo_quirofano vacio o 99:99
--   6. Codigos en MAYUSCULAS
--   7. Catalogos de referencia en plata: cat_entidad (35 filas) y cat_clues (CATCLUES completo,
--      sin deduplicar; la deduplicacion se hace al construir gold).
--   8. Alcance: solo afecprin G400-G409, G410, G411, G412, G418, G419 (plata.cie10_alcance_epi);
--      afec y proced se filtran por los id que quedan en egresos. Descripciones: plata.cat_cie10.
-- Pendiente (solo diagnostico): duplicados afec, ids huerfanos, fechas, CIE-10,
--   centinelas 8/88/-1 en columnas categoricas.
-- NOTA: la regla 5 para munic/loc/derhab esta pendiente de revision con los catalogos
--   (derhab G = GRATUIDAD es valor valido segun CATDEREC).
-- =====================================================================

DROP SCHEMA IF EXISTS gold CASCADE;
CREATE SCHEMA IF NOT EXISTS plata;

CREATE OR REPLACE FUNCTION plata.f_fecha(t TEXT) RETURNS DATE LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN BTRIM(t) ~ '^\d{4}-\d{2}-\d{2}$' THEN BTRIM(t)::date
    WHEN BTRIM(t) ~ '^\d{2}/\d{2}/\d{4}$' THEN to_date(BTRIM(t),'DD/MM/YYYY')
  END $$;

CREATE OR REPLACE FUNCTION plata.f_hora(t TEXT) RETURNS TIME LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN BTRIM(t) ~ '^([01]\d|2[0-3]):[0-5]\d$' THEN BTRIM(t)::time END $$;

CREATE TABLE IF NOT EXISTS plata.log_etl (
    ejecucion  TIMESTAMPTZ DEFAULT now(),
    tabla      TEXT,
    regla      TEXT,
    filas      BIGINT
);

-- Catalogo de entidades (separador '|')
DROP TABLE IF EXISTS plata.cat_entidad;
CREATE TABLE plata.cat_entidad (
    edo      VARCHAR(2) PRIMARY KEY,
    descrip  TEXT NOT NULL
);
\copy plata.cat_entidad (edo, descrip) FROM '/tmp/catalogo/CATENTIDADES.csv' WITH (FORMAT csv, HEADER true, DELIMITER '|', ENCODING 'UTF8')

-- Catalogo CLUES (separador '|', LATIN1, 23 columnas)
DROP TABLE IF EXISTS plata.cat_clues;
CREATE TABLE plata.cat_clues (
    clues                    VARCHAR(11),
    nombre_unidad            TEXT,
    clave_entidad            VARCHAR(2),
    nombre_entidad           TEXT,
    clave_municipio          VARCHAR(3),
    nombre_municipio         TEXT,
    clave_localidad          VARCHAR(4),
    nombre_localidad         TEXT,
    clave_jurisdiccion       TEXT,
    nombre_jurisdiccion      TEXT,
    clave_institucion        TEXT,
    nombre_institucion       TEXT,
    clave_tipo_establecim    TEXT,
    nombre_tipo_establecim   TEXT,
    clave_tipologia          TEXT,
    nombre_tipologia         TEXT,
    clave_ins_adm            TEXT,
    nombre_ins_adm           TEXT,
    clave_nivel_atencion     TEXT,
    nivel_atencion           TEXT,
    clave_estatus_operacion  TEXT,
    nombre_estatus_operacion TEXT,
    clues_anterior           TEXT
);

\copy plata.cat_clues FROM '/tmp/catalogo/CATCLUES.csv' WITH (FORMAT csv, HEADER true, DELIMITER '|', QUOTE E'\x01', ENCODING 'UTF8')

CREATE INDEX ix_cat_clues_clues ON plata.cat_clues (clues);

-- Catalogo CIE-10 (solo CLAVE y NOMBRE; lo genera script/preparar_cie10.py)
DROP TABLE IF EXISTS plata.cat_cie10;
CREATE TABLE plata.cat_cie10 (
    clave   TEXT PRIMARY KEY,
    nombre  TEXT NOT NULL
);
\copy plata.cat_cie10 FROM '/tmp/catalogo/CAT_CIE10_LIMPIO.csv' WITH (FORMAT csv, HEADER true, DELIMITER '|', QUOTE E'\x01', ENCODING 'UTF8')

-- Alcance del estudio: afeccion principal G400-G409 y G410,G411,G412,G418,G419
-- Catalogo de procedimientos CIE-9-MC (CVE_PROC = promed; lo genera script/preparar_cie9.py)
DROP TABLE IF EXISTS plata.cat_cie9;
CREATE TABLE plata.cat_cie9 (
    cve_proc VARCHAR(6) PRIMARY KEY,
    descrip  TEXT NOT NULL
);
\copy plata.cat_cie9 FROM '/tmp/catalogo/CAT_CIE9_LIMPIO.csv' WITH (FORMAT csv, HEADER true, DELIMITER '|', QUOTE E'\x01', ENCODING 'UTF8')

DROP TABLE IF EXISTS plata.cie10_alcance_epi;
CREATE TABLE plata.cie10_alcance_epi (clave TEXT PRIMARY KEY);
INSERT INTO plata.cie10_alcance_epi VALUES ('G400'),('G401'),('G402'),('G403'),('G404'),('G405'),('G406'),('G407'),('G408'),('G409'),('G410'),('G411'),('G412'),('G418'),('G419');

DO $$
BEGIN
  IF (SELECT COUNT(*) FROM plata.cie10_alcance_epi a JOIN plata.cat_cie10 c ON c.clave = a.clave) <> 15 THEN
    RAISE EXCEPTION 'cat_cie10 no contiene los 15 codigos del alcance; revisa dataset/catalogo/CAT_CIE_10_2026.csv';
  END IF;
END $$;

BEGIN;

DO $$
BEGIN
  IF (SELECT COUNT(*) FROM bronce.afec_epi_2026) = 0
  OR (SELECT COUNT(*) FROM bronce.proced_epi_2026) = 0
  OR (SELECT COUNT(*) FROM bronce.egresos_epi_2026) = 0 THEN
    RAISE EXCEPTION 'Alguna tabla de bronce esta vacia; carga bronce antes de ejecutar plata';
  END IF;
  IF (SELECT COUNT(*) FROM plata.cat_entidad) <> 35 THEN
    RAISE EXCEPTION 'cat_entidad debe tener 35 filas';
  END IF;
  IF (SELECT COUNT(*) FROM plata.cat_clues) = 0 THEN
    RAISE EXCEPTION 'cat_clues esta vacia; revisa dataset/catalogo/CATCLUES.csv';
  END IF;
END $$;

DROP TABLE IF EXISTS plata.ids_alcance_epi;
CREATE TABLE plata.ids_alcance_epi AS
SELECT DISTINCT BTRIM(id)::integer AS id
FROM bronce.egresos_epi_2026
WHERE UPPER(BTRIM(afecprin)) IN (SELECT clave FROM plata.cie10_alcance_epi);

DROP TABLE IF EXISTS plata.afec_epi_2026;
CREATE TABLE plata.afec_epi_2026 (
    id            INTEGER    NOT NULL,
    afec          VARCHAR(4) NOT NULL,
    numafec       SMALLINT   NOT NULL,
    archivo_base  TEXT,
    fecha_carga   TIMESTAMPTZ
);

DROP TABLE IF EXISTS plata.proced_epi_2026;
CREATE TABLE plata.proced_epi_2026 (
    id               INTEGER    NOT NULL,
    numpromed        SMALLINT   NOT NULL,
    promed           VARCHAR(4) NOT NULL,
    tipo             CHAR(1),
    anest            SMALLINT,
    quirof           SMALLINT,
    tiempo_quirofano TIME,
    archivo_base     TEXT,
    fecha_carga      TIMESTAMPTZ
);

DROP TABLE IF EXISTS plata.egresos_epi_2026;
CREATE TABLE plata.egresos_epi_2026 (
    id                  INTEGER,
    clues               VARCHAR(11),
    egreso              DATE,
    ingre               DATE,
    dias_esta           SMALLINT,
    tuhpsiq             SMALLINT,
    servhc              SMALLINT,
    servhp              SMALLINT,
    cveedad             SMALLINT,
    edad                SMALLINT,
    nacioen             SMALLINT,
    sexo                SMALLINT,
    peso                NUMERIC(7,3),
    talla               SMALLINT,
    derhab              VARCHAR(3),
    entidad             VARCHAR(2),
    munic               VARCHAR(3),
    loc                 VARCHAR(4),
    indigena            SMALLINT,
    habla_lengua        SMALLINT,
    lengua_indigena     VARCHAR(4),
    tipserv             SMALLINT,
    servicioingre       SMALLINT,
    servicio02          SMALLINT,
    servicio03          SMALLINT,
    servicioegre        SMALLINT,
    proced              SMALLINT,
    cluesproced         VARCHAR(11),
    motegre             SMALLINT,
    cluesreferido       VARCHAR(11),
    diag_ini            VARCHAR(4),
    afecprin            VARCHAR(4),
    vez                 SMALLINT,
    infec               SMALLINT,
    causaext            VARCHAR(4),
    mes_estadistico     SMALLINT,
    estado_conyugal_key SMALLINT,
    mp                  SMALLINT,
    gestas              SMALLINT,
    partos              SMALLINT,
    abortos             SMALLINT,
    hayprod             SMALLINT,
    tipaten             SMALLINT,
    gestac              SMALLINT,
    producto            SMALLINT,
    tipnaci             SMALLINT,
    planfam             SMALLINT,
    cesareas            SMALLINT,
    total_productos     SMALLINT,
    fecha_corte         DATE,
    archivo_base        TEXT,
    fecha_carga         TIMESTAMPTZ
);

INSERT INTO plata.afec_epi_2026
SELECT BTRIM(id)::integer, UPPER(BTRIM(afec)), BTRIM(numafec)::smallint, archivo_base, fecha_carga
FROM bronce.afec_epi_2026
WHERE BTRIM(id)::integer IN (SELECT id FROM plata.ids_alcance_epi);

INSERT INTO plata.proced_epi_2026
SELECT BTRIM(id)::integer,
       BTRIM(numpromed)::smallint,
       LPAD(BTRIM(promed),4,'0'),
       UPPER(NULLIF(BTRIM(tipo),'')),
       COALESCE(NULLIF(BTRIM(anest),'')::smallint,0),
       COALESCE(NULLIF(BTRIM(quirof),'')::smallint,0),
       plata.f_hora(tiempo_quirofano),
       archivo_base, fecha_carga
FROM bronce.proced_epi_2026
WHERE BTRIM(id)::integer IN (SELECT id FROM plata.ids_alcance_epi);

INSERT INTO plata.egresos_epi_2026
SELECT
    BTRIM(id)::integer,
    COALESCE(UPPER(NULLIF(BTRIM(clues),'')),'n/a'),
    plata.f_fecha(egreso),
    plata.f_fecha(ingre),
    NULLIF(BTRIM(dias_esta),'')::smallint,
    NULLIF(BTRIM(tuhpsiq),'')::smallint,
    NULLIF(BTRIM(servhc),'')::smallint,
    NULLIF(BTRIM(servhp),'')::smallint,
    NULLIF(BTRIM(cveedad),'')::smallint,
    NULLIF(NULLIF(BTRIM(edad),'')::smallint,999),
    NULLIF(BTRIM(nacioen),'')::smallint,
    NULLIF(BTRIM(sexo),'')::smallint,
    NULLIF(NULLIF(BTRIM(peso),'')::numeric(7,3),999),
    NULLIF(NULLIF(BTRIM(talla),'')::smallint,999),
    CASE WHEN derhab_p IS NULL OR derhab_p IN ('99','G') THEN 'n/a' ELSE derhab_p END,
    COALESCE(entidad_p,'00'),
    CASE WHEN munic_p IS NULL OR munic_p IN ('999') THEN 'n/a' ELSE munic_p END,
    CASE WHEN loc_p IS NULL OR loc_p IN ('9999') THEN 'n/a' ELSE loc_p END,
    NULLIF(BTRIM(indigena),'')::smallint,
    NULLIF(BTRIM(habla_lengua),'')::smallint,
    CASE WHEN lengua_indigena_p IS NULL OR lengua_indigena_p IN ('8888','9999') THEN 'n/a' ELSE lengua_indigena_p END,
    NULLIF(BTRIM(tipserv),'')::smallint,
    NULLIF(BTRIM(servicioingre),'')::smallint,
    NULLIF(BTRIM(servicio02),'')::smallint,
    NULLIF(BTRIM(servicio03),'')::smallint,
    NULLIF(BTRIM(servicioegre),'')::smallint,
    NULLIF(BTRIM(proced),'')::smallint,
    COALESCE(UPPER(NULLIF(BTRIM(cluesproced),'')),'n/a'),
    NULLIF(BTRIM(motegre),'')::smallint,
    COALESCE(UPPER(NULLIF(BTRIM(cluesreferido),'')),'n/a'),
    COALESCE(UPPER(NULLIF(BTRIM(diag_ini),'')),'n/a'),
    COALESCE(UPPER(NULLIF(BTRIM(afecprin),'')),'n/a'),
    NULLIF(BTRIM(vez),'')::smallint,
    NULLIF(BTRIM(infec),'')::smallint,
    CASE WHEN causaext_p IS NULL OR causaext_p IN ('8888') THEN 'n/a' ELSE causaext_p END,
    NULLIF(BTRIM(mes_estadistico),'')::smallint,
    NULLIF(BTRIM(estado_conyugal_key),'')::smallint,
    NULLIF(BTRIM(mp),'')::smallint,
    COALESCE(NULLIF(BTRIM(gestas),'')::smallint,0),
    COALESCE(NULLIF(BTRIM(partos),'')::smallint,0),
    COALESCE(NULLIF(BTRIM(abortos),'')::smallint,0),
    NULLIF(BTRIM(hayprod),'')::smallint,
    NULLIF(BTRIM(tipaten),'')::smallint,
    NULLIF(BTRIM(gestac),'')::smallint,
    NULLIF(BTRIM(producto),'')::smallint,
    NULLIF(BTRIM(tipnaci),'')::smallint,
    NULLIF(BTRIM(planfam),'')::smallint,
    COALESCE(NULLIF(BTRIM(cesareas),'')::smallint,0),
    NULLIF(BTRIM(total_productos),'')::smallint,
    plata.f_fecha(fecha_corte),
    archivo_base,
    fecha_carga
FROM (
  SELECT b.*,
         LPAD(NULLIF(BTRIM(entidad),''),2,'0') AS entidad_p,
         LPAD(NULLIF(BTRIM(munic),''),3,'0') AS munic_p,
         LPAD(NULLIF(BTRIM(loc),''),4,'0') AS loc_p,
         LPAD(NULLIF(BTRIM(lengua_indigena),''),4,'0') AS lengua_indigena_p,
         UPPER(NULLIF(BTRIM(derhab),'')) AS derhab_p,
         UPPER(NULLIF(BTRIM(causaext),'')) AS causaext_p
  FROM bronce.egresos_epi_2026 b
  WHERE UPPER(BTRIM(b.afecprin)) IN (SELECT clave FROM plata.cie10_alcance_epi)
) b;

DO $$
BEGIN
  IF (SELECT COUNT(*) FROM bronce.afec_epi_2026 WHERE BTRIM(id)::integer IN (SELECT id FROM plata.ids_alcance_epi)) <> (SELECT COUNT(*) FROM plata.afec_epi_2026)
  OR (SELECT COUNT(*) FROM bronce.proced_epi_2026 WHERE BTRIM(id)::integer IN (SELECT id FROM plata.ids_alcance_epi)) <> (SELECT COUNT(*) FROM plata.proced_epi_2026)
  OR (SELECT COUNT(*) FROM bronce.egresos_epi_2026 WHERE UPPER(BTRIM(afecprin)) IN (SELECT clave FROM plata.cie10_alcance_epi)) <> (SELECT COUNT(*) FROM plata.egresos_epi_2026) THEN
    RAISE EXCEPTION 'Los conteos de bronce (dentro del alcance CIE-10) y plata no coinciden';
  END IF;
END $$;

INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'EXCLUIDOS: afecprin fuera del alcance G400-G409/G410-G412/G418/G419', COUNT(*) FROM bronce.egresos_epi_2026 WHERE NOT COALESCE(UPPER(BTRIM(afecprin)) IN (SELECT clave FROM plata.cie10_alcance_epi), FALSE);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'afec', 'EXCLUIDOS: ids fuera del alcance', COUNT(*) FROM bronce.afec_epi_2026 WHERE BTRIM(id)::integer NOT IN (SELECT id FROM plata.ids_alcance_epi);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'EXCLUIDOS: ids fuera del alcance', COUNT(*) FROM bronce.proced_epi_2026 WHERE BTRIM(id)::integer NOT IN (SELECT id FROM plata.ids_alcance_epi);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'afec', 'filas cargadas (bronce)', COUNT(*) FROM bronce.afec_epi_2026 WHERE TRUE;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'afec', 'afec en minuscula -> mayuscula', COUNT(*) FROM bronce.afec_epi_2026 WHERE afec <> UPPER(afec);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'filas cargadas (bronce)', COUNT(*) FROM bronce.proced_epi_2026 WHERE TRUE;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'tiempo_quirofano vacio -> NULL', COUNT(*) FROM bronce.proced_epi_2026 WHERE NULLIF(BTRIM(tiempo_quirofano),'') IS NULL;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'tiempo_quirofano invalido (99:99) -> NULL', COUNT(*) FROM bronce.proced_epi_2026 WHERE NULLIF(BTRIM(tiempo_quirofano),'') IS NOT NULL AND plata.f_hora(tiempo_quirofano) IS NULL;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'promed sin ceros a la izquierda -> LPAD 4', COUNT(*) FROM bronce.proced_epi_2026 WHERE LENGTH(BTRIM(promed)) < 4;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'anest/quirof vacios -> 0', COUNT(*) FROM bronce.proced_epi_2026 WHERE NULLIF(BTRIM(anest),'') IS NULL OR NULLIF(BTRIM(quirof),'') IS NULL;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'filas cargadas (bronce)', COUNT(*) FROM bronce.egresos_epi_2026 WHERE TRUE;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'fecha no convertible -> NULL', COUNT(*) FROM bronce.egresos_epi_2026 WHERE (NULLIF(BTRIM(egreso),'') IS NOT NULL AND plata.f_fecha(egreso) IS NULL) OR (NULLIF(BTRIM(ingre),'') IS NOT NULL AND plata.f_fecha(ingre) IS NULL) OR (NULLIF(BTRIM(fecha_corte),'') IS NOT NULL AND plata.f_fecha(fecha_corte) IS NULL);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'entidad/munic/loc/lengua con ceros restaurados (LPAD)', COUNT(*) FROM bronce.egresos_epi_2026 WHERE LENGTH(BTRIM(entidad))<2 OR LENGTH(BTRIM(munic))<3 OR LENGTH(BTRIM(loc))<4 OR LENGTH(BTRIM(lengua_indigena))<4;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'entidad vacia -> 00 (NO ESPECIFICADO)', COUNT(*) FROM bronce.egresos_epi_2026 WHERE NULLIF(BTRIM(entidad),'') IS NULL;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'entidad 00/88/99 conservada como codigo (catalogo)', COUNT(*) FROM bronce.egresos_epi_2026 WHERE LPAD(NULLIF(BTRIM(entidad),''),2,'0') IN ('00','88','99');
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'munic 999 -> n/a', COUNT(*) FROM bronce.egresos_epi_2026 WHERE LPAD(NULLIF(BTRIM(munic),''),3,'0') = '999';
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'loc 9999 -> n/a', COUNT(*) FROM bronce.egresos_epi_2026 WHERE LPAD(NULLIF(BTRIM(loc),''),4,'0') = '9999';
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'lengua_indigena 8888/9999 -> n/a', COUNT(*) FROM bronce.egresos_epi_2026 WHERE LPAD(NULLIF(BTRIM(lengua_indigena),''),4,'0') IN ('8888','9999');
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'causaext 8888 -> n/a', COUNT(*) FROM bronce.egresos_epi_2026 WHERE BTRIM(causaext) = '8888';
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'derhab 99/G -> n/a', COUNT(*) FROM bronce.egresos_epi_2026 WHERE UPPER(BTRIM(derhab)) IN ('99','G');
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'edad 999 -> NULL', COUNT(*) FROM bronce.egresos_epi_2026 WHERE BTRIM(edad) = '999';
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'peso 999 -> NULL', COUNT(*) FROM bronce.egresos_epi_2026 WHERE NULLIF(BTRIM(peso),'')::numeric = 999;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'talla 999 -> NULL', COUNT(*) FROM bronce.egresos_epi_2026 WHERE BTRIM(talla) = '999';
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'cluesproced vacio -> n/a', COUNT(*) FROM bronce.egresos_epi_2026 WHERE NULLIF(BTRIM(cluesproced),'') IS NULL;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'cluesreferido vacio -> n/a', COUNT(*) FROM bronce.egresos_epi_2026 WHERE NULLIF(BTRIM(cluesreferido),'') IS NULL;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'gestas/partos/abortos/cesareas vacio -> 0', COUNT(*) FROM bronce.egresos_epi_2026 WHERE NULLIF(BTRIM(gestas),'') IS NULL OR NULLIF(BTRIM(partos),'') IS NULL OR NULLIF(BTRIM(abortos),'') IS NULL OR NULLIF(BTRIM(cesareas),'') IS NULL;

INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'afec', 'DIAG duplicados (id,numafec) - filas sobrantes', COALESCE(SUM(n-1),0) FROM (SELECT id, numafec, COUNT(*) n FROM plata.afec_epi_2026 GROUP BY 1,2 HAVING COUNT(*)>1) d WHERE TRUE;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'afec', 'DIAG id sin registro en egresos', COUNT(*) FROM plata.afec_epi_2026 a WHERE NOT EXISTS (SELECT 1 FROM plata.egresos_epi_2026 e WHERE e.id=a.id);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'DIAG id sin registro en egresos', COUNT(*) FROM plata.proced_epi_2026 p WHERE NOT EXISTS (SELECT 1 FROM plata.egresos_epi_2026 e WHERE e.id=p.id);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG egreso anterior a ingreso', COUNT(*) FROM plata.egresos_epi_2026 WHERE egreso < ingre;
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG entidad sin registro en cat_entidad', COUNT(*) FROM plata.egresos_epi_2026 e WHERE NOT EXISTS (SELECT 1 FROM plata.cat_entidad c WHERE c.edo=e.entidad);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG clues sin registro en cat_clues (filas)', COUNT(*) FROM plata.egresos_epi_2026 e WHERE NOT EXISTS (SELECT 1 FROM plata.cat_clues k WHERE UPPER(BTRIM(k.clues)) = e.clues);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG cluesproced sin registro en cat_clues (filas)', COUNT(*) FROM plata.egresos_epi_2026 e WHERE e.cluesproced <> 'n/a' AND NOT EXISTS (SELECT 1 FROM plata.cat_clues k WHERE UPPER(BTRIM(k.clues)) = e.cluesproced);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG cluesreferido sin registro en cat_clues (filas)', COUNT(*) FROM plata.egresos_epi_2026 e WHERE e.cluesreferido <> 'n/a' AND NOT EXISTS (SELECT 1 FROM plata.cat_clues k WHERE UPPER(BTRIM(k.clues)) = e.cluesreferido);
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG clues con formato invalido', COUNT(*) FROM plata.egresos_epi_2026 WHERE clues !~ '^[A-Z]{5}[0-9]{6}$';
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG diag_ini/afecprin fuera de formato CIE-10', COUNT(*) FROM plata.egresos_epi_2026 WHERE diag_ini !~ '^[A-Z][0-9]{2}[0-9X]$' OR afecprin !~ '^[A-Z][0-9]{2}[0-9X]$';
INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'afec', 'DIAG afec fuera de formato CIE-10', COUNT(*) FROM plata.afec_epi_2026 WHERE afec !~ '^[A-Z][0-9]{2}[0-9X]$';

INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG afecprin sin registro en cat_cie10', COUNT(*) FROM plata.egresos_epi_2026 e WHERE NOT EXISTS (SELECT 1 FROM plata.cat_cie10 c WHERE c.clave = e.afecprin);

INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'DIAG promed sin registro en cat_cie9', COUNT(*) FROM plata.proced_epi_2026 p WHERE NOT EXISTS (SELECT 1 FROM plata.cat_cie9 c WHERE c.cve_proc = p.promed);

COMMIT;

SELECT 'afec' AS tabla, (SELECT COUNT(*) FROM bronce.afec_epi_2026) AS bronce, (SELECT COUNT(*) FROM plata.afec_epi_2026) AS plata
UNION ALL SELECT 'proced',  (SELECT COUNT(*) FROM bronce.proced_epi_2026),  (SELECT COUNT(*) FROM plata.proced_epi_2026)
UNION ALL SELECT 'egresos', (SELECT COUNT(*) FROM bronce.egresos_epi_2026), (SELECT COUNT(*) FROM plata.egresos_epi_2026);

SELECT tabla, regla, filas
FROM plata.log_etl
WHERE ejecucion = (SELECT MAX(ejecucion) FROM plata.log_etl)
ORDER BY tabla, regla;

SELECT e.entidad, c.descrip, COUNT(*) AS filas
FROM plata.egresos_epi_2026 e
LEFT JOIN plata.cat_entidad c ON c.edo = e.entidad
GROUP BY 1,2 ORDER BY 1;

SELECT COUNT(*) AS unidades_catalogo,
       COUNT(DISTINCT clues) AS clues_distintos,
       COUNT(*) - COUNT(DISTINCT clues) AS filas_repetidas
FROM plata.cat_clues;