#!/usr/bin/env bash
# Emite un certificado firmado por la CA de PaaS.net.
#
# Uso:  ./issue-cert.sh <nombre> <SAN> [server|client]
#   server (por defecto): certificado de servidor TLS; SAN obligatorio.
#   client: certificado de usuario (VPN); el SAN no se usa, pase "-".
#
# Ej.:  ./issue-cert.sh wordpress.paasnet.lan "DNS:wordpress.paasnet.lan,IP:10.10.10.12"
#       ./issue-cert.sh laptop - client
#
# Genera en ca/issued/:  <nombre>.key  <nombre>.crt  <nombre>.fullchain.crt
set -euo pipefail

[[ $# -ge 2 && $# -le 3 ]] || { sed -n '2,12p' "$0" >&2; exit 1; }
NOMBRE="$1"
TIPO="${3:-server}"
[[ "$TIPO" == server || "$TIPO" == client ]] || { echo "Tipo invalido: $TIPO" >&2; exit 1; }
# openssl expande todo el .cnf, asi que SAN debe existir aunque un cliente no lo use.
export SAN="$2"
[[ "$TIPO" == client ]] && export SAN="DNS:unused"
export CA_DIR
CA_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$CA_DIR"
[[ -f ca.crt ]] || { echo "Falta la CA: corra ./setup-ca.sh primero." >&2; exit 1; }

# 1. Llave privada (RSA 2048).
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "issued/$NOMBRE.key"
chmod 600 "issued/$NOMBRE.key"

# 2. Solicitud de firma (CSR): pide un certificado para su llave publica.
openssl req -config openssl-ca.cnf -new -key "issued/$NOMBRE.key" \
  -subj "/O=PaaS.net/CN=$NOMBRE" -out "issued/$NOMBRE.csr"

# 3. La CA firma la CSR y registra el certificado en su base (db/index.txt).
openssl ca -batch -config openssl-ca.cnf -extensions "v3_$TIPO" -notext \
  -in "issued/$NOMBRE.csr" -out "issued/$NOMBRE.crt"
rm -f "issued/$NOMBRE.csr"

# 4. Cadena completa (certificado + CA), lo que sirve nginx/Apache.
cat "issued/$NOMBRE.crt" ca.crt > "issued/$NOMBRE.fullchain.crt"

# 5. Verificacion: debe validar contra nuestra CA.
openssl verify -CAfile ca.crt "issued/$NOMBRE.crt"
if [[ "$TIPO" == server ]]; then
  openssl x509 -in "issued/$NOMBRE.crt" -noout -subject -dates -ext subjectAltName
else
  openssl x509 -in "issued/$NOMBRE.crt" -noout -subject -dates -ext extendedKeyUsage
fi
