from pathlib import Path

CARPETA = Path(__file__).resolve().parent.parent / 'dataset' / 'catalogo'
CATALOGOS = ['CATENTIDADRES.csv', 'CATCLUES.csv']

for nombre in CATALOGOS:
    ruta = CARPETA / nombre
    datos = ruta.read_bytes()
    try:
        datos.decode('utf-8')
        print(f'{nombre}: ya esta en UTF-8')
        continue
    except UnicodeDecodeError:
        pass
    try:
        texto = datos.decode('cp1252')
    except UnicodeDecodeError:
        texto = datos.decode('latin1')
    ruta.write_bytes(texto.encode('utf-8'))
    print(f'{nombre}: convertido a UTF-8')