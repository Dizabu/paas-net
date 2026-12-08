#!/usr/bin/env bash
# Revision rapida de PaaS.net: una linea por comprobacion (OK / FALLA), en el orden de la rubrica.
# No es una prueba profunda: confirma que todo esta arriba y responde. Dura ~1 minuto.
#
# Uso:  ./scripts/revision-rapida.sh
# Antes: VPN conectada (sudo openvpn --config clients/laptop.ovpn) y ~4 minutos tras encender la laptop.
cd "$(dirname "$0")/.." || exit 1
export PATH=$PATH:/snap/bin
export K="-i .ssh-keys/paas_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=8"
CA=ca/ca.crt
IP_AWS=98.94.149.10
DOM=passnet-diego.duckdns.org
vm() { ssh $K paas@10.10.10.$1 "${@:2}"; }   # 11=db, 12=web, 13=k8s
aws_ssh() { ssh $K ubuntu@$IP_AWS "$@"; }
export -f vm aws_ssh
export CA IP_AWS DOM

ok=0; mal=0
# chk "descripcion" 'comando'  -> el comando imprime un detalle corto y sale con 0 si todo esta bien.
chk() {
  local d="$1" c="$2" out rc
  out=$(timeout "${TMO:-45}" bash -c "$c" 2>&1); rc=$?
  if [ $rc -eq 0 ]; then printf "  [ OK ]  %-46s %s\n" "$d" "$out"; ok=$((ok+1))
  else printf "  [FALLA] %-46s %s\n" "$d" "$(echo "$out" | tail -1 | cut -c1-70)"; mal=$((mal+1)); fi
}
sec() { printf "\n%s\n" "$1"; }

sec "Laptop"
chk "KVM y las 3 VMs corriendo" 'test -e /dev/kvm; for v in db web k8s; do virsh -c qemu:///system domstate $v | grep -q running || { echo "$v apagada"; exit 1; }; done; echo "db web k8s running"'
chk "VPN de la laptop (tap0 10.9.0.10)" 'ip -br addr show tap0 | grep -q 10.9.0.10 && echo "conectada"'
chk "Puente hacia el CMS" '[ "$(systemctl --user is-active paasnet-cms-forward)" = active ] && echo "activo"'
chk "Disco con espacio (> 5 GB libres)" 'l=$(df -BG --output=avail / | tail -1 | tr -dc 0-9); [ "$l" -gt 5 ] && echo "${l} GB libres"'

sec "Rubro 1: BD, web y CMS sin contenedores"
chk "MySQL en db y NO en web" '[ "$(vm 11 "systemctl is-active mysql")" = active ] && [ "$(vm 12 "dpkg -l mysql-server 2>/dev/null | grep -c ^ii")" = 0 ] && echo "db activo, web sin MySQL"'
chk "WordPress usa la base remota" 'vm 12 "sudo grep -q \"DB_HOST.*10.10.10.11\" /var/www/wordpress/wp-config.php" && echo "DB_HOST = 10.10.10.11"'
chk "wordpress.paasnet.lan por HTTPS (CA propia)" 'c=$(curl -sS -m 20 --cacert $CA --resolve wordpress.paasnet.lan:443:10.10.10.12 -L -o /dev/null -w "%{http_code}" https://wordpress.paasnet.lan/); [ "$c" = 200 ] && echo "HTTP 200"'

sec "Rubro 2: VPN con IaC"
chk "AWS: OpenVPN TAP (1194) y TUN (1195) activos" 'o=$(aws_ssh "systemctl is-active openvpn-server@server openvpn-server@tun"); [ "$(echo "$o" | grep -c ^active)" = 2 ] && echo "los dos activos"'
chk "El trafico sale por AWS" 'ip=$(curl -s -m 15 https://ifconfig.me); [ "$ip" = $IP_AWS ] && echo "$IP_AWS" || { echo "sale por ${ip:-nada} (VPN sin conectar?)"; exit 1; }'

sec "Rubro 3: CMS en Kubernetes"
chk "Pods de WordPress y MariaDB Running" 'vm 13 "sudo k3s kubectl -n cms get pods --no-headers" | awk "{split(\$2,a,\"/\"); if(a[1]!=a[2]||\$3!=\"Running\")b=1; n++} END{exit(b||n<2)}" && echo "2 pods listos"'
chk "cms.paasnet.lan por HTTPS (CA propia)" 'c=$(curl -sS -m 20 --cacert $CA --resolve cms.paasnet.lan:443:10.10.10.13 -L -o /dev/null -w "%{http_code}" https://cms.paasnet.lan/); [ "$c" = 200 ] && echo "HTTP 200"'

sec "Rubro 4: acceso publico con dominio"
chk "DNS publico apunta a AWS" '[ "$(dig +short $DOM @8.8.8.8 | head -1)" = $IP_AWS ] && echo "$DOM -> $IP_AWS"'
chk "Certificado de Let's Encrypt" 'echo | openssl s_client -connect $DOM:443 -servername $DOM 2>/dev/null | openssl x509 -noout -issuer | grep -q "Let.s Encrypt" && echo "emisor Lets Encrypt"'
chk "Sitio publico responde" 'c=$(curl -sS -m 30 -L -o /dev/null -w "%{http_code}" https://$DOM/); [ "$c" = 200 ] && echo "HTTP 200" || { echo "HTTP $c (VPN o puente caidos?)"; exit 1; }'
chk "Renovacion automatica (certbot.timer)" '[ "$(aws_ssh "systemctl is-active certbot.timer")" = active ] && echo "activo"'

sec "Rubro 5: Docker Compose (6 servicios + Git extra)"
TMO=150 chk "dns, www, dhcp, owncloud, mail, schleuder, git" './scripts/check_services.py | tail -1 | grep -q "^7/7" && echo "7/7 correctos"'

printf "\nResultado: %d OK, %d con FALLA\n" "$ok" "$mal"
[ "$mal" -eq 0 ] && echo "Todo listo para la demostracion." || echo "Revisar las lineas con FALLA (ver 'Si algo falla en vivo' en docs/guia-defensa.md)."
exit $((mal > 0))
