#!/usr/bin/env bash
# Uso (desde la raiz del repo): bash script/ejecutar_oro_vista.sh
# Requiere: plata ya ejecutada (bash script/ejecutar_plata.sh), que incluye plata.cat_clues
# Crea el modelo estrella y gold.vista_sobrevivientes_epi (ambos dentro de oro_epi_2026.sql)
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SQL="$DIR/oro_epi_2026.sql"

[ -f "$SQL" ] || { echo "Falta $SQL"; exit 1; }

docker start postgres-epi >/dev/null 2>&1 || true

HAY_CLUES=$(docker exec -i postgres-epi psql -U estudiante -d epi_sql -tAc \
  "SELECT to_regclass('plata.cat_clues') IS NOT NULL")
[ "$HAY_CLUES" = "t" ] || { echo "Falta plata.cat_clues: ejecuta primero bash script/ejecutar_plata.sh"; exit 1; }

docker cp "$SQL" postgres-epi:/tmp/oro_epi_2026.sql
docker exec -i postgres-epi psql -U estudiante -d epi_sql -v ON_ERROR_STOP=1 -f /tmp/oro_epi_2026.sql

# Validacion: la vista no debe duplicar ni perder egresos
docker exec -i postgres-epi psql -U estudiante -d epi_sql -v ON_ERROR_STOP=1 -c \
  "SELECT (SELECT COUNT(*) FROM gold.vista_sobrevivientes_epi) AS filas_vista,
          (SELECT COUNT(*) FROM plata.egresos_epi_2026
            WHERE afecprin IN (SELECT clave FROM plata.cie10_alcance_epi) AND motegre <> 5) AS esperadas;"
