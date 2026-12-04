-- =====================================================================
-- Capa BRONCE - Proyecto epi 2026 (base: epi_sql, usuario: estudiante)
-- Ejecucion (desde /workspaces/epilepsia_2026, con los CSV ya copiados al contenedor):
--   docker exec -i postgres-epi psql -U estudiante -d epi_sql -f /tmp/bronce_epi_2026.sql
-- Requiere: docker cp ./dataset/. postgres-epi:/tmp/dataset/
-- =====================================================================

-- 1. Esquemas
CREATE SCHEMA IF NOT EXISTS bronce;
CREATE SCHEMA IF NOT EXISTS plata;
CREATE SCHEMA IF NOT EXISTS oro;

-- 2. Tablas (carga cruda: todo TEXT + columnas de auditoria)
DROP TABLE IF EXISTS bronce.afec_epi_2026;
CREATE TABLE bronce.afec_epi_2026 (
    id            TEXT,
    afec          TEXT,
    numafec       TEXT,
    archivo_base  TEXT        DEFAULT 'afec_epi_2026.csv',
    fecha_carga   TIMESTAMPTZ DEFAULT now()
);

DROP TABLE IF EXISTS bronce.egresos_epi_2026;
CREATE TABLE bronce.egresos_epi_2026 (
    id TEXT,
    clues TEXT,
    egreso TEXT,
    ingre TEXT,
    dias_esta TEXT,
    tuhpsiq TEXT,
    servhc TEXT,
    servhp TEXT,
    cveedad TEXT,
    edad TEXT,
    nacioen TEXT,
    sexo TEXT,
    peso TEXT,
    talla TEXT,
    derhab TEXT,
    entidad TEXT,
    munic TEXT,
    loc TEXT,
    indigena TEXT,
    habla_lengua TEXT,
    lengua_indigena TEXT,
    tipserv TEXT,
    servicioingre TEXT,
    servicio02 TEXT,
    servicio03 TEXT,
    servicioegre TEXT,
    proced TEXT,
    cluesproced TEXT,
    motegre TEXT,
    cluesreferido TEXT,
    diag_ini TEXT,
    afecprin TEXT,
    vez TEXT,
    infec TEXT,
    causaext TEXT,
    mes_estadistico TEXT,
    estado_conyugal_key TEXT,
    mp TEXT,
    gestas TEXT,
    partos TEXT,
    abortos TEXT,
    hayprod TEXT,
    tipaten TEXT,
    gestac TEXT,
    producto TEXT,
    tipnaci TEXT,
    planfam TEXT,
    cesareas TEXT,
    total_productos TEXT,
    fecha_corte TEXT,
    archivo_base  TEXT        DEFAULT 'egresos_epi_2026.csv',
    fecha_carga   TIMESTAMPTZ DEFAULT now()
);

DROP TABLE IF EXISTS bronce.proced_epi_2026;
CREATE TABLE bronce.proced_epi_2026 (
    id                TEXT,
    numpromed         TEXT,
    promed            TEXT,
    tipo              TEXT,
    anest             TEXT,
    quirof            TEXT,
    tiempo_quirofano  TEXT,
    archivo_base      TEXT        DEFAULT 'proced_epi_2026.csv',
    fecha_carga       TIMESTAMPTZ DEFAULT now()
);

-- 3. Verificar estructura
\d bronce.afec_epi_2026
\d bronce.egresos_epi_2026
\d bronce.proced_epi_2026
\dt bronce.*

-- 4. Carga (rutas dentro del contenedor)
\copy bronce.afec_epi_2026 (id, afec, numafec) FROM '/tmp/dataset/afec_epi_2026.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')

\copy bronce.proced_epi_2026 (id, numpromed, promed, tipo, anest, quirof, tiempo_quirofano) FROM '/tmp/dataset/proced_epi_2026.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')

\copy bronce.egresos_epi_2026 (id, clues, egreso, ingre, dias_esta, tuhpsiq, servhc, servhp, cveedad, edad, nacioen, sexo, peso, talla, derhab, entidad, munic, loc, indigena, habla_lengua, lengua_indigena, tipserv, servicioingre, servicio02, servicio03, servicioegre, proced, cluesproced, motegre, cluesreferido, diag_ini, afecprin, vez, infec, causaext, mes_estadistico, estado_conyugal_key, mp, gestas, partos, abortos, hayprod, tipaten, gestac, producto, tipnaci, planfam, cesareas, total_productos, fecha_corte) FROM '/tmp/dataset/egresos_epi_2026.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')

-- 5. Verificar conteos (comparar con: wc -l archivo.csv  menos 1)
SELECT 'afec_epi_2026'    AS tabla, COUNT(*) AS filas FROM bronce.afec_epi_2026
UNION ALL
SELECT 'egresos_epi_2026', COUNT(*) FROM bronce.egresos_epi_2026
UNION ALL
SELECT 'proced_epi_2026',  COUNT(*) FROM bronce.proced_epi_2026;
