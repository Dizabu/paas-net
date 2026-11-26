#!/bin/bash
# Arranque del contenedor Schleuder:
#  1. crea (una sola vez) la clave de la API y deja configurado schleuder-cli
#  2. levanta el demonio de la API de Schleuder (solo en localhost)
#  3. deja Postfix en primer plano como proceso principal
set -euo pipefail

CFG=/etc/schleuder/schleuder.yml
CLI_DIR=/root/.schleuder-cli
KEYFILE=/var/lib/schleuder/api-key

# El volumen /var/lib/schleuder conserva la clave entre reinicios.
if [[ ! -s $KEYFILE ]]; then
  head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$KEYFILE"
  chown schleuder:schleuder "$KEYFILE"; chmod 600 "$KEYFILE"
fi
API_KEY="$(cat "$KEYFILE")"

# Registrar la clave en schleuder.yml (valid_api_keys) si todavia no esta.
grep -q -- "- $API_KEY" "$CFG" || sed -i "s|^\(\s*\)valid_api_keys:.*|\1valid_api_keys:\n\1  - $API_KEY|" "$CFG"

# Configuracion del cliente: fija la huella del certificado TLS de la API.
# schleuder-cli compara la huella como texto exacto con el SHA-256 en hex, en MINUSCULAS y SIN
# dos puntos (ver ssl_verify_callback en su helper.rb).
FPR="$(openssl x509 -in /etc/schleuder/schleuder-certificate.pem -noout -fingerprint -sha256 | cut -d= -f2 | tr -d : | tr A-F a-f)"
mkdir -p "$CLI_DIR"
cat > "$CLI_DIR/schleuder-cli.yml" <<CLI
host: localhost
port: 4443
tls_fingerprint: "$FPR"
api_key: $API_KEY
CLI
chmod 600 "$CLI_DIR/schleuder-cli.yml"

chown -R schleuder:schleuder /var/lib/schleuder /var/log/schleuder

# API de Schleuder como usuario schleuder, en segundo plano.
su -s /bin/bash schleuder -c 'schleuder-api-daemon' &

# Postfix en primer plano (PID principal del contenedor).
exec postfix start-fg
