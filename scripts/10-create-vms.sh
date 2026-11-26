#!/usr/bin/env bash
# Crea las VMs del proyecto:
#   db  (10.10.10.11)  -> MySQL                       (rubro BD + Web + CMS sin contenedores)
#   web (10.10.10.12)  -> Apache + PHP + WordPress    (idem)
#   k8s (10.10.10.13)  -> k3s: WordPress en Kubernetes
# Usa una imagen cloud de Ubuntu 24.04 con discos "thin" (qcow2 con respaldo),
# asi cada VM ocupa pocos GB reales aunque su disco virtual sea de 12G.
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
IMG_DIR="$RAIZ/.vm-images"
BASE="$IMG_DIR/noble-server-cloudimg-amd64.img"
BASE_URL="https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
LLAVE_DIR="$RAIZ/.ssh-keys"
VIRSH="virsh -c qemu:///system"

[[ -e /dev/kvm ]] || { echo "Falta /dev/kvm: corra primero scripts/00-host-setup.sh" >&2; exit 1; }
mkdir -p "$IMG_DIR" "$LLAVE_DIR"

# Llave SSH propia del proyecto (no se sube al repo: esta en .gitignore).
if [[ ! -f "$LLAVE_DIR/paas_ed25519" ]]; then
  ssh-keygen -t ed25519 -N "" -C "paas-net" -f "$LLAVE_DIR/paas_ed25519"
fi

if [[ ! -f "$BASE" ]]; then
  echo ">> Descargando imagen base (~600 MB)..."
  curl -fL --progress-bar -o "$BASE" "$BASE_URL"
fi

# Red virtual (idempotente).
if ! $VIRSH net-info paasnet &>/dev/null; then
  $VIRSH net-define "$RAIZ/infra/libvirt/paasnet.xml"
fi
# Si la red ya existia sin la reserva de la VM k8s, se agrega en caliente (no afecta a db/web).
if ! $VIRSH net-dumpxml paasnet | grep -q "name='k8s'"; then
  $VIRSH net-update paasnet add ip-dhcp-host \
    "<host mac='52:54:00:10:10:13' name='k8s' ip='10.10.10.13'/>" --live --config
fi
$VIRSH net-autostart paasnet >/dev/null
$VIRSH net-start paasnet 2>/dev/null || true

crear_vm() {
  local nombre="$1" mac="$2" ram_mb="$3"
  if $VIRSH dominfo "$nombre" &>/dev/null; then
    echo ">> $nombre ya existe, se omite."
    return
  fi
  local disco="$IMG_DIR/$nombre.qcow2"
  qemu-img create -q -f qcow2 -F qcow2 -b "$BASE" "$disco" 12G

  # cloud-init: usuario "paas" con sudo y la llave publica del proyecto.
  local ci="$IMG_DIR/$nombre-cidata"
  mkdir -p "$ci"
  cat > "$ci/user-data" <<EOF
#cloud-config
hostname: $nombre
users:
  - name: paas
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - $(cat "$LLAVE_DIR/paas_ed25519.pub")
ssh_pwauth: false
EOF
  echo "instance-id: $nombre" > "$ci/meta-data"
  cloud-localds "$IMG_DIR/$nombre-seed.iso" "$ci/user-data" "$ci/meta-data"

  # driver.discard=unmap: el host recupera el espacio que la VM libera (se usa con fstrim).
  virt-install --connect qemu:///system \
    --name "$nombre" --memory "$ram_mb" --vcpus 2 --cpu host-passthrough \
    --disk "path=$disco,format=qcow2,driver.discard=unmap" \
    --disk "path=$IMG_DIR/$nombre-seed.iso,device=cdrom" \
    --network "network=paasnet,mac=$mac" \
    --os-variant ubuntu24.04 --import --noautoconsole
  echo ">> $nombre creada."
}

crear_vm db  52:54:00:10:10:11 1536
crear_vm web 52:54:00:10:10:12 2048
crear_vm k8s 52:54:00:10:10:13 3072   # k3s: Kubernetes con WordPress + MariaDB

cat <<EOF

VMs en marcha. En ~1 minuto deberian responder:
  ssh -i $LLAVE_DIR/paas_ed25519 paas@10.10.10.11   # db
  ssh -i $LLAVE_DIR/paas_ed25519 paas@10.10.10.12   # web
  ssh -i $LLAVE_DIR/paas_ed25519 paas@10.10.10.13   # k8s
EOF
