#!/usr/bin/env bash
# Ejecutar desde /workspaces/Epilepsia2026
set -e
git pull --ff-only origin main
docker start postgres-epi >/dev/null 2>&1 || true
docker exec postgres-epi mkdir -p /tmp/dataset
docker cp ./dataset/. postgres-epi:/tmp/dataset/
docker cp ./bronce_epi_2026.sql postgres-epi:/tmp/bronce_epi_2026.sql
docker exec postgres-epi ls -lah /tmp/dataset
docker exec -i postgres-epi psql -U estudiante -d epi_sql -f /tmp/bronce_epi_2026.sql
for f in afec egresos proced; do echo "$f: $(( $(wc -l < dataset/${f}_epi_2026.csv) - 1 )) filas en CSV"; done
