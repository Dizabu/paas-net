#!/usr/bin/env bash
# Crea la entidad certificadora raiz de PaaS.net con OpenSSL (una sola vez).
# Resultado: ca/ca.crt (publico, se instala en los clientes) y ca/private/ca.key (SECRETO).
set -euo pipefail

export CA_DIR
# openssl expande todo el .cnf, incluida la seccion v3_server que usa $ENV::SAN;
# para crear la raiz no se usa, pero la variable debe existir.
export SAN="DNS:unused"
CA_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$CA_DIR"

if [[ -f ca.crt ]]; then
  echo "La CA ya existe (ca/ca.crt). Para rehacerla borre ca/ca.crt, ca/private y ca/db." >&2
  exit 0
fi

# Estructura que necesita "openssl ca": base de certificados emitidos y numero de serie.
mkdir -p private db/newcerts issued
chmod 700 private
: > db/index.txt
echo 1000 > db/serial

# Llave privada de la CA: RSA 4096. Queda sin contrasena para poder automatizar el
# laboratorio; se protege con permisos 600 y esta en .gitignore. En produccion llevaria
# contrasena (-aes256) y viviria offline.
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -out private/ca.key
chmod 600 private/ca.key

# Certificado raiz autofirmado, valido 10 anios.
openssl req -config openssl-ca.cnf -new -x509 -sha256 -days 3650 \
  -key private/ca.key -extensions v3_ca \
  -subj "/O=PaaS.net/CN=PaaS.net Root CA" -out ca.crt

echo "CA creada:"
openssl x509 -in ca.crt -noout -subject -issuer -dates -ext basicConstraints,keyUsage
