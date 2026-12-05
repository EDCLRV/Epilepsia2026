import csv, io
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent / 'dataset'
ENTRADA = RAIZ / 'CAT_CIE9.csv'
SALIDA = RAIZ / 'catalogo' / 'CAT_CIE9_LIMPIO.csv'
REQUERIDOS = ['8703', '8891', '8914', '0124']

if not ENTRADA.exists() or ENTRADA.stat().st_size < 1000:
    raise SystemExit('Falta dataset/CAT_CIE9.csv')

texto = ENTRADA.read_bytes().decode('utf-8-sig').lstrip('\r\n\ufeff')
filas = list(csv.reader(io.StringIO(texto, newline='')))
cab = [c.strip().upper() for c in filas[0]]
i_cve, i_des = cab.index('CVE_PROC'), cab.index('DESCRIP')

claves = {}
for f in filas[1:]:
    if len(f) <= max(i_cve, i_des):
        continue
    c = f[i_cve].strip().upper()
    d = ' '.join(f[i_des].replace('|', '/').split())
    if c and d:
        claves.setdefault(c, d)

faltan = [c for c in REQUERIDOS if c not in claves]
if faltan or len(claves) < 1000:
    raise SystemExit(f'Catalogo CIE-9 incompleto: {len(claves)} claves; faltan {faltan}')

SALIDA.parent.mkdir(exist_ok=True)
with SALIDA.open('w', encoding='utf-8', newline='') as fh:
    fh.write('cve_proc|descrip\n')
    for c, d in claves.items():
        fh.write(f'{c}|{d}\n')
print(f'{ENTRADA.name}: {len(claves)} claves -> {SALIDA.name}')
