#!/usr/bin/env bash
# Uso (desde la raiz del repo): bash script/exportar_sobrevivientes.sh
# Requiere: oro ya ejecutado (bash script/ejecutar_oro_vista.sh), que crea gold.vista_sobrevivientes_epi
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SALIDA="$DIR/../dataset/dataset_sobrevivientes_epi.csv"

docker start postgres-epi >/dev/null 2>&1 || true

HAY_VISTA=$(docker exec -i postgres-epi psql -U estudiante -d epi_sql -tAc \
  "SELECT to_regclass('gold.vista_sobrevivientes_epi') IS NOT NULL")
[ "$HAY_VISTA" = "t" ] || { echo "Falta gold.vista_sobrevivientes_epi: ejecuta primero bash script/ejecutar_oro_vista.sh"; exit 1; }

docker exec -i postgres-epi psql -U estudiante -d epi_sql -v ON_ERROR_STOP=1 -c \
  "\copy (SELECT * FROM gold.vista_sobrevivientes_epi ORDER BY id) TO '/tmp/dataset_sobrevivientes_epi.csv' CSV HEADER"
docker cp postgres-epi:/tmp/dataset_sobrevivientes_epi.csv "$SALIDA"

FILAS=$(( $(wc -l < "$SALIDA") - 1 ))
ESPERADAS=$(docker exec -i postgres-epi psql -U estudiante -d epi_sql -tAc \
  "SELECT COUNT(*) FROM gold.vista_sobrevivientes_epi")
[ "$FILAS" -eq "$ESPERADAS" ] || { echo "CSV con $FILAS filas, la vista tiene $ESPERADAS"; exit 1; }
echo "OK: $SALIDA ($FILAS filas)"
