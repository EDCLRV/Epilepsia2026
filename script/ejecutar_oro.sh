#!/usr/bin/env bash
# Uso (desde la raiz del repo): bash script/ejecutar_oro.sh
# Requiere: plata ya ejecutada (bash script/ejecutar_plata.sh), que incluye plata.cat_clues
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SQL="$DIR/../dataset/oro_epi_2026.sql"
[ -f "$SQL" ] || { echo "Falta $SQL"; exit 1; }
docker start postgres-epi >/dev/null 2>&1 || true
docker cp "$SQL" postgres-epi:/tmp/oro_epi_2026.sql
docker exec -i postgres-epi psql -U estudiante -d epi_sql -v ON_ERROR_STOP=1 -f /tmp/oro_epi_2026.sql
