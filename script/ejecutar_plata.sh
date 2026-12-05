#!/usr/bin/env bash
# Uso (desde la raiz del repo): bash script/ejecutar_plata.sh
# Requiere: bronce cargado y catalogos en dataset/catalogo/ (se convierten a UTF-8 automaticamente)
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAT="$DIR/../dataset/catalogo"
SQL="$DIR/../dataset/plata_etl_epi_2026.sql"
for f in "$CAT/CATENTIDADES.csv" "$CAT/CATCLUES.csv" "$SQL"; do
  [ -f "$f" ] || { echo "Falta $f"; exit 1; }
done
python3 "$DIR/../dataset/preparar_catalogo.py" || { echo "Fallo la conversion de catalogos"; exit 1; }
python3 "$DIR/preparar_cie10.py" || { echo "Fallo preparar_cie10"; exit 1; }
python3 "$DIR/preparar_cie9.py" || { echo "Fallo preparar_cie9"; exit 1; }
docker start postgres-epi >/dev/null 2>&1 || true
docker exec postgres-epi rm -rf /tmp/catalogo
docker exec postgres-epi mkdir -p /tmp/catalogo
docker cp "$CAT/." postgres-epi:/tmp/catalogo/
docker cp "$SQL" postgres-epi:/tmp/plata_etl_epi_2026.sql
docker exec -i postgres-epi psql -U estudiante -d epi_sql -v ON_ERROR_STOP=1 -f /tmp/plata_etl_epi_2026.sql
