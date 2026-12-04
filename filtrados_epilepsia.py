import pandas as pd

# Solo G40.0 ... G40.9 (G400, G401, ..., G409); excluye G41-G49 y G40.A/G40.B
codigos_epilepsia = tuple(f'G40{i}' for i in range(10))
LEER = dict(sep='|', chunksize=200000, encoding='latin1', dtype=str)


def limpiar_cols(df):
    df.columns = (df.columns
                  .str.replace('ï»¿', '', regex=False)
                  .str.replace('\ufeff', '', regex=False)
                  .str.strip())
    return df


def normalizar_cie(serie):
    # Quita espacios y puntos (G40.9 -> G409) y pasa a mayúsculas
    return (serie.fillna('').str.strip().str.upper()
                 .str.replace('.', '', regex=False))


def filtrar(archivo, condicion, salida):
    partes = []
    for chunk in pd.read_csv(archivo, **LEER):
        chunk = limpiar_cols(chunk)
        partes.append(chunk[condicion(chunk)])
    df = pd.concat(partes, ignore_index=True)
    df.to_csv(salida, index=False, encoding='utf-8-sig')
    print(f"-> {archivo}: {len(df)} filas")
    return df


print("Leyendo EGRESOS...")
df_egresos = filtrar(
    'Egresos_2026.txt',
    lambda c: normalizar_cie(c['AFECPRIN']).str.startswith(codigos_epilepsia),
    'egresos_epilepsia_2026.csv',
)
ids_epilepsia = set(df_egresos['ID'].str.strip())
print(f"IDs únicos con epilepsia: {len(ids_epilepsia)}")

print("Leyendo PROCEDIMIENTOS...")
filtrar('Procedimientos_2026.txt',
        lambda c: c['ID'].str.strip().isin(ids_epilepsia),
        'proced_epilepsia_2026.csv')

print("Leyendo AFECCIONES...")
filtrar('Afecciones_2026.txt',
        lambda c: c['ID'].str.strip().isin(ids_epilepsia),
        'afec_epilepsia_2026.csv')
