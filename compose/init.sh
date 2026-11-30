#!/usr/bin/env bash
# Prepara lo que necesitan los servicios antes de `docker compose up`:
#   - .env con contrasenas aleatorias (no va al repo)
#   - certificados de www/cloud y mail, firmados por la CA propia
#   - cuentas de correo (con la contrasena ya "hasheada")
# Es idempotente: no pisa lo que ya existe.
set -euo pipefail
cd "$(dirname "$0")"
CA=../ca

[[ -f $CA/ca.crt ]] || { echo "Falta la CA: corra ../ca/setup-ca.sh primero." >&2; exit 1; }

aleatoria() { openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 20; }

# 1. Contrasenas
if [[ ! -f .env ]]; then
  umask 077
  cat > .env <<ENV
DB_ROOT_PASSWORD=$(aleatoria)
DB_PASSWORD=$(aleatoria)
OWNCLOUD_ADMIN_PASSWORD=$(aleatoria)
MAIL_PASSWORD=$(aleatoria)
ENV
  echo ">> .env creado"
fi
# Servicio Git (extra): la contrasena se agrega si el .env es anterior a este servicio.
grep -q '^GIT_ADMIN_PASSWORD=' .env || printf 'GIT_ADMIN_PASSWORD=%s\n' "$(aleatoria)" >> .env
# shellcheck disable=SC1091
source .env

# 2. Certificados (el de www cubre tambien cloud, porque nginx atiende ambos nombres)
if [[ ! -f $CA/issued/www.paasnet.lan.crt ]]; then
  $CA/issue-cert.sh www.paasnet.lan \
    "DNS:www.paasnet.lan,DNS:cloud.paasnet.lan,IP:172.30.0.10"
fi
if [[ ! -f $CA/issued/mail.paasnet.lan.crt ]]; then
  $CA/issue-cert.sh mail.paasnet.lan \
    "DNS:mail.paasnet.lan,DNS:paasnet.lan,IP:172.30.0.25"
fi

# Git (Gitea) tiene su propio certificado: asi no se toca el de www/cloud.
if [[ ! -f $CA/issued/git.paasnet.lan.crt ]]; then
  $CA/issue-cert.sh git.paasnet.lan "DNS:git.paasnet.lan,IP:172.30.0.10"
fi

# 3. Cuentas de correo: usuario@dominio|{SHA512-CRYPT}hash. Todas con MAIL_PASSWORD.
if [[ ! -f mail/config/postfix-accounts.cf ]]; then
  : > mail/config/postfix-accounts.cf
  for u in admin ana beto; do
    printf '%s@paasnet.lan|{SHA512-CRYPT}%s\n' "$u" "$(openssl passwd -6 "$MAIL_PASSWORD")" \
      >> mail/config/postfix-accounts.cf
  done
  chmod 600 mail/config/postfix-accounts.cf
  echo ">> cuentas de correo creadas: admin, ana, beto @paasnet.lan"
fi

echo "Listo. Contrasenas en compose/.env. Ahora: docker compose up -d --build"
