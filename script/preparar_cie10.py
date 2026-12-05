import csv, io
from pathlib import Path

CARPETA = Path(__file__).resolve().parent.parent / 'dataset' / 'catalogo'
ENTRADA = next((CARPETA / n for n in ('CAT_CIE_10_2026.csv', 'CAT_CIE_10_2021.csv')
                if (CARPETA / n).exists() and (CARPETA / n).stat().st_size > 1000), None)
SALIDA = CARPETA / 'CAT_CIE10_LIMPIO.csv'
REQUERIDOS = ['G400', 'G401', 'G402', 'G403', 'G404', 'G405', 'G406', 'G407', 'G408', 'G409',
              'G410', 'G411', 'G412', 'G418', 'G419']

if ENTRADA is None:
    raise SystemExit('No hay CAT_CIE_10_2026.csv (ni 2021) con contenido en dataset/catalogo/')

datos = ENTRADA.read_bytes()
texto = None
for enc in ('utf-8-sig', 'cp1252', 'latin1'):
    try:
        texto = datos.decode(enc)
        break
    except UnicodeDecodeError:
        continue
texto = texto.lstrip('\r\n\ufeff')
primera = texto.split('\n', 1)[0]
delim = '|' if primera.count('|') > primera.count(',') else ','

filas = list(csv.reader(io.StringIO(texto, newline=''), delimiter=delim))
cab = [c.strip().lstrip('\ufeff').upper() for c in filas[0]]
i_clave, i_nombre = cab.index('CLAVE'), cab.index('NOMBRE')

claves = {}
for f in filas[1:]:
    if len(f) <= max(i_clave, i_nombre):
        continue
    c = f[i_clave].strip().upper()
    n = ' '.join(f[i_nombre].replace('|', '/').split())
    if c:
        claves.setdefault(c, n)

faltan = [c for c in REQUERIDOS if c not in claves]
if faltan or len(claves) < 10000:
    raise SystemExit(f'Catalogo CIE-10 incompleto: {len(claves)} claves; faltan {faltan}')

with SALIDA.open('w', encoding='utf-8', newline='') as fh:
    fh.write('clave|nombre\n')
    for c, n in claves.items():
        fh.write(f'{c}|{n}\n')
print(f'{ENTRADA.name} (sep "{delim}"): {len(claves)} claves -> {SALIDA.name}')