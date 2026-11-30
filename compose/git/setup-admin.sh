#!/usr/bin/env bash
# Crea el administrador de Gitea (idempotente). Usuario: paasadmin; clave: GIT_ADMIN_PASSWORD de compose/.env.
# ("admin" esta reservado por Gitea, por eso no se usa ese nombre.)
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source .env
if docker exec -u git paas-git gitea admin user list 2>/dev/null | grep -qw paasadmin; then
  echo ">> paasadmin ya existe"
else
  docker exec -u git paas-git gitea admin user create --admin --username paasadmin \
    --email paasadmin@paasnet.lan --password "$GIT_ADMIN_PASSWORD" --must-change-password=false
  echo ">> paasadmin creado"
fi
