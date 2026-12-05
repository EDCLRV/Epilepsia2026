cat > script/preparar_cie10.py <<'PYEOF'
import csv, io
from pathlib import Path

CARPETA = Path(__file__).resolve().parent.parent / 'dataset' / 'catalogo'
ENTRADA = CARPETA / 'CAT_CIE_10_2021.csv'
SALIDA = CARPETA / 'CAT_CIE10_LIMPIO.csv'
REQUERIDOS = ['G400','G401','G402','G403','G404','G405','G406','G407','G408','G409',
              'G410','G411','G412','G418','G419']

datos = ENTRADA.read_bytes()
try:
    texto = datos.decode('utf-8')
except UnicodeDecodeError:
    try:
        texto = datos.decode('cp1252')
    except UnicodeDecodeError:
        texto = datos.decode('latin1')
texto = texto.lstrip('\r\n')
filas = list(csv.reader(io.StringIO(texto, newline=''), delimiter='|', quoting=csv.QUOTE_NONE))
cab = [c.strip().upper() for c in filas[0]]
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
print(f'CAT_CIE10_LIMPIO.csv: {len(claves)} claves')
PYEOF

sed -i 's/\r$//' script/ejecutar_plata.sh
grep -q preparar_cie10 script/ejecutar_plata.sh || sed -i '/^docker start postgres-epi/i python3 "$DIR/preparar_cie10.py" || { echo "Fallo preparar_cie10"; exit 1; }' script/ejecutar_plata.sh
grep -n "preparar" script/ejecutar_plata.sh