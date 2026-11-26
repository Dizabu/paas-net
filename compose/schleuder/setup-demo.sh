#!/usr/bin/env bash
# Prepara la lista de demostracion dev@lists.paasnet.lan en el contenedor de Schleuder:
#   1. genera llaves GPG para ana y beto (en schleuder/demo-gnupg, que NO va al repo)
#   2. crea la lista (administra ana) y suscribe a ana y beto con su huella
# Es idempotente. Requiere el contenedor paas-schleuder en marcha.
set -euo pipefail
cd "$(dirname "$0")"

LISTA=dev@lists.paasnet.lan
export GNUPGHOME="$PWD/demo-gnupg"
S="docker exec paas-schleuder schleuder-cli"

mkdir -p -m 700 "$GNUPGHOME"

for u in ana beto; do
  gpg --list-keys "$u@paasnet.lan" >/dev/null 2>&1 \
    || gpg --batch --quiet --passphrase '' --quick-generate-key "$u@paasnet.lan" default default never
  gpg --armor --export "$u@paasnet.lan" > "$GNUPGHOME/$u.pub"
  docker cp "$GNUPGHOME/$u.pub" "paas-schleuder:/tmp/$u.pub"
done

# La huella de la llave PRINCIPAL (la primera linea "fpr" de gpg).
huella() { gpg --list-keys --with-colons "$1@paasnet.lan" | awk -F: '/^fpr/{print $10; exit}'; }

# "lists new" importa la llave de ana y la suscribe como administradora.
if ! $S lists list | grep -qx "$LISTA"; then
  $S lists new "$LISTA" ana@paasnet.lan /tmp/ana.pub >/dev/null
fi

# "subscriptions new" con un archivo importa la llave y suscribe en un solo paso.
# (No se usa "keys import": falla si la llave ya esta en el llavero de la lista.)
if ! $S subscriptions list "$LISTA" | grep -q "^beto@paasnet.lan"; then
  $S subscriptions new "$LISTA" beto@paasnet.lan /tmp/beto.pub >/dev/null
fi

# Se fija la huella a mano: cada archivo trae llave principal + subllave y Schleuder
# no puede adivinar cual usar.
for u in ana beto; do
  $S subscriptions set "$LISTA" "$u@paasnet.lan" fingerprint "$(huella "$u")" >/dev/null
done

# La lista solo acepta correo cifrado (lo que pide el enunciado). Sin esto, Schleuder
# acepta texto plano y solo garantiza que lo que SALE va cifrado (send_encrypted_only).
$S lists set "$LISTA" receive_encrypted_only true >/dev/null

echo "Lista $LISTA lista:"
$S subscriptions list "$LISTA"
