#!/usr/bin/env bash
# Uso (desde la raiz del repo): bash script/ejecutar_plata.sh
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAIZ="$DIR/.."
CAT="$RAIZ/dataset/catalogo"
SQL="$RAIZ/dataset/plata_etl_epi_2026.sql"
PY="$RAIZ/dataset/preparar_catalogo.py"

for f in "$CAT/CATENTIDADRES.csv" "$CAT/CATCLUES.csv" "$SQL" "$PY"; do
  [ -f "$f" ] || { echo "Falta $f"; exit 1; }
done

python3 "$PY" || { echo "Fallo la conversion de catalogos"; exit 1; }
docker start postgres-epi >/dev/null 2>&1 || true
docker exec postgres-epi rm -rf /tmp/catalogo
docker exec postgres-epi mkdir -p /tmp/catalogo
docker cp "$CAT/." postgres-epi:/tmp/catalogo/
docker cp "$SQL" postgres-epi:/tmp/plata_etl_epi_2026.sql
docker exec -i postgres-epi psql -U estudiante -d epi_sql -v ON_ERROR_STOP=1 -f /tmp/plata_etl_epi_2026.sql
