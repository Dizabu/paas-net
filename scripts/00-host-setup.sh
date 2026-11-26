#!/usr/bin/env bash
# Prepara el host (Ubuntu 24.04) para correr las VMs de PaaS.net con KVM/libvirt.
# Necesita root:   sudo ./scripts/00-host-setup.sh
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Ejecute con sudo." >&2
  exit 1
fi
USUARIO="${SUDO_USER:-$USER}"

# 1. Paquetes: hipervisor, herramientas de VM y de IaC.
apt-get update
apt-get install -y \
  qemu-system-x86 libvirt-daemon-system libvirt-clients virtinst \
  cloud-image-utils ansible

# 2. El modulo KVM para AMD no estaba cargado (no existia /dev/kvm).
#    Si falla con "disabled by bios", hay que activar SVM Mode en la BIOS.
modprobe kvm_amd
echo kvm_amd > /etc/modules-load.d/kvm_amd.conf   # que sobreviva al reinicio

# 3. Permisos: el usuario administra libvirt sin sudo (requiere volver a iniciar sesion).
usermod -aG libvirt,kvm "$USUARIO"
systemctl enable --now libvirtd

echo
echo "Listo. Cierre sesion y vuelva a entrar, luego verifique con:"
echo "  ls -l /dev/kvm && virsh -c qemu:///system list --all"
echo
echo "AVISO: con kvm_amd cargado, VirtualBox (la VM 'kali uchis') puede no arrancar."
echo "       Para volver a VirtualBox:  sudo modprobe -r kvm_amd kvm"
