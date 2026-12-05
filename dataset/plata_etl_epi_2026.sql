-- =====================================================================
-- ETL PLATA - Proyecto epi 2026   (bronce -> plata)   v4
-- Base: epi_sql | Usuario: estudiante | Contenedor: postgres-epi
-- Catalogos: dataset/catalogo/ -> /tmp/catalogo/ dentro del contenedor (separador '|')
--   CATENTIDADRES.csv (UTF8) y CATCLUES.csv (LATIN1)
-- Ejecucion: bash script/ejecutar_plata.sh
-- Reglas (todas dentro del INSERT ... SELECT, sin UPDATE posterior):
--   1. BTRIM en todo texto; vacio -> n/a (texto), 0 (conteos), NULL (DATE/TIME/medidas)
--   2. Tipos de dato correctos (INTEGER, SMALLINT, NUMERIC, DATE, TIME, VARCHAR)
--   3. Claves con ceros a la izquierda (LPAD): entidad 2, munic 3, loc 4, lengua_indigena 4, promed 4
--   4. entidad: 00/88/99 se CONSERVAN (CATENTIDADRES: NO ESPECIFICADO, NO APLICA, SE IGNORA);
--      entidad vacia -> 00
--   5. Centinelas -> 'n/a': munic 999, loc 9999, lengua 8888/9999, causaext 8888, derhab 99/G
--      Centinelas -> NULL: edad/peso/talla 999, tiempo_quirofano vacio o 99:99
--   6. Codigos en MAYUSCULAS
--   7. Catalogos de referencia en plata: cat_entidad (35 filas) y cat_clues (CATCLUES completo,
--      sin deduplicar; la deduplicacion se hace al construir gold).
-- Pendiente (solo diagnostico): duplicados afec, ids huerfanos, fechas, CIE-10,
--   centinelas 8/88/-1 en columnas categoricas.
-- NOTA: la regla 5 para munic/loc/derhab esta pendiente de revision con los catalogos
--   (derhab G = GRATUIDAD es valor valido segun CATDEREC).
-- =====================================================================

cp dataset/plata_etl_epi_2026.sql dataset/plata_etl_epi_2026.sql.bak
python3 - <<'PYEOF'
p = 'dataset/plata_etl_epi_2026.sql'
s = open(p, encoding='utf-8').read().replace('\r\n', '\n')
CODIGOS = ['G400','G401','G402','G403','G404','G405','G406','G407','G408','G409',
           'G410','G411','G412','G418','G419']
VALORES = ','.join(f"('{c}')" for c in CODIGOS)

def una_vez(txt):
    assert s.count(txt) == 1, f'ancla no unica o ausente: {txt[:60]}'

a1 = "CREATE INDEX ix_cat_clues_clues ON plata.cat_clues (clues);\n"
una_vez(a1)
BLOQUE_CAT = r'''
-- Catalogo CIE-10 (solo CLAVE y NOMBRE; lo genera script/preparar_cie10.py)
DROP TABLE IF EXISTS plata.cat_cie10;
CREATE TABLE plata.cat_cie10 (
    clave   TEXT PRIMARY KEY,
    nombre  TEXT NOT NULL
);
\copy plata.cat_cie10 FROM '/tmp/catalogo/CAT_CIE10_LIMPIO.csv' WITH (FORMAT csv, HEADER true, DELIMITER '|', QUOTE E'\x01', ENCODING 'UTF8')

-- Alcance del estudio: afeccion principal G400-G409 y G410,G411,G412,G418,G419
DROP TABLE IF EXISTS plata.cie10_alcance_epi;
CREATE TABLE plata.cie10_alcance_epi (clave TEXT PRIMARY KEY);
INSERT INTO plata.cie10_alcance_epi VALUES ''' + VALORES + r''';

DO $$
BEGIN
  IF (SELECT COUNT(*) FROM plata.cie10_alcance_epi a JOIN plata.cat_cie10 c ON c.clave = a.clave) <> 15 THEN
    RAISE EXCEPTION 'cat_cie10 no contiene los 15 codigos del alcance; revisa dataset/catalogo/CAT_CIE_10_2021.csv';
  END IF;
END $$;
'''
s = s.replace(a1, a1 + BLOQUE_CAT)

a2 = "DROP TABLE IF EXISTS plata.afec_epi_2026;\n"
una_vez(a2)
BLOQUE_IDS = '''DROP TABLE IF EXISTS plata.ids_alcance_epi;
CREATE TABLE plata.ids_alcance_epi AS
SELECT DISTINCT BTRIM(id)::integer AS id
FROM bronce.egresos_epi_2026
WHERE UPPER(BTRIM(afecprin)) IN (SELECT clave FROM plata.cie10_alcance_epi);

'''
s = s.replace(a2, BLOQUE_IDS + a2)

for viejo, nuevo in (
    ("FROM bronce.afec_epi_2026;", "FROM bronce.afec_epi_2026\nWHERE BTRIM(id)::integer IN (SELECT id FROM plata.ids_alcance_epi);"),
    ("FROM bronce.proced_epi_2026;", "FROM bronce.proced_epi_2026\nWHERE BTRIM(id)::integer IN (SELECT id FROM plata.ids_alcance_epi);"),
    ("  FROM bronce.egresos_epi_2026 b\n) b;",
     "  FROM bronce.egresos_epi_2026 b\n  WHERE UPPER(BTRIM(b.afecprin)) IN (SELECT clave FROM plata.cie10_alcance_epi)\n) b;"),
):
    una_vez(viejo)
    s = s.replace(viejo, nuevo)

m = s.index("Los conteos de bronce y plata no coinciden")
ini = s.rfind("DO $$", 0, m)
fin = s.index("END $$;", m) + len("END $$;")
NUEVO_CHECK = '''DO $$
BEGIN
  IF (SELECT COUNT(*) FROM bronce.afec_epi_2026 WHERE BTRIM(id)::integer IN (SELECT id FROM plata.ids_alcance_epi)) <> (SELECT COUNT(*) FROM plata.afec_epi_2026)
  OR (SELECT COUNT(*) FROM bronce.proced_epi_2026 WHERE BTRIM(id)::integer IN (SELECT id FROM plata.ids_alcance_epi)) <> (SELECT COUNT(*) FROM plata.proced_epi_2026)
  OR (SELECT COUNT(*) FROM bronce.egresos_epi_2026 WHERE UPPER(BTRIM(afecprin)) IN (SELECT clave FROM plata.cie10_alcance_epi)) <> (SELECT COUNT(*) FROM plata.egresos_epi_2026) THEN
    RAISE EXCEPTION 'Los conteos de bronce (dentro del alcance CIE-10) y plata no coinciden';
  END IF;
END $$;'''
s = s[:ini] + NUEVO_CHECK + s[fin:]

a3 = "INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'afec', 'filas cargadas (bronce)'"
una_vez(a3)
LOGS = ("INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'EXCLUIDOS: afecprin fuera del alcance G400-G409/G410-G412/G418/G419', COUNT(*) FROM bronce.egresos_epi_2026 WHERE NOT COALESCE(UPPER(BTRIM(afecprin)) IN (SELECT clave FROM plata.cie10_alcance_epi), FALSE);\n"
        "INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'afec', 'EXCLUIDOS: ids fuera del alcance', COUNT(*) FROM bronce.afec_epi_2026 WHERE BTRIM(id)::integer NOT IN (SELECT id FROM plata.ids_alcance_epi);\n"
        "INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'proced', 'EXCLUIDOS: ids fuera del alcance', COUNT(*) FROM bronce.proced_epi_2026 WHERE BTRIM(id)::integer NOT IN (SELECT id FROM plata.ids_alcance_epi);\n")
s = s.replace(a3, LOGS + a3)

a4 = "COMMIT;"
assert s.count(a4) == 1
DIAG = ("INSERT INTO plata.log_etl (tabla, regla, filas) SELECT 'egresos', 'DIAG afecprin sin registro en cat_cie10', COUNT(*) FROM plata.egresos_epi_2026 e WHERE NOT EXISTS (SELECT 1 FROM plata.cat_cie10 c WHERE c.clave = e.afecprin);\n\n")
s = s.replace(a4, DIAG + a4)

a5 = "-- Pendiente (solo diagnostico)"
if s.count(a5) == 1:
    s = s.replace(a5, "--   8. Alcance: solo afecprin G400-G409, G410, G411, G412, G418, G419 (plata.cie10_alcance_epi);\n--      afec y proced se filtran por los id que quedan en egresos. Descripciones: plata.cat_cie10.\n" + a5)

open(p, 'w', encoding='utf-8', newline='\n').write(s)
print('plata_etl_epi_2026.sql actualizado')
PYEOF























