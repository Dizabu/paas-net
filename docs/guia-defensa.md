# Guía de defensa: recorrido por lo que evalúa el profesor

Un solo recorrido, rubro por rubro, en el orden de la rúbrica. En cada rubro: **qué se evalúa**, **qué debe
poder explicar cada uno** (los dos integrantes deben poder explicar cualquier parte), **la prueba** y **la
evidencia**. Todos los comandos están probados. Este archivo es una ayuda de trabajo; no forma parte del PDF.

> Si un servicio falla en vivo, el enunciado lo cuenta como 0 y descuenta puntos por cada error. Por eso se
> hace primero la **verificación previa** y solo se demuestra lo que ya pasó.

---

## 0. Antes de empezar

1. Encender la laptop e iniciar sesión. Las VMs, los contenedores y el puente arrancan solos.
2. **Conectar la VPN** y dejar esa terminal abierta (es lo único manual):
   ```bash
   sudo openvpn --config ~/Documents/paas-net/clients/laptop.ovpn
   ```
3. Esperar unos **4 minutos**: Kubernetes (Traefik) es lo último en estar listo.
4. En **otra** terminal, preparar los atajos (una vez por terminal):
   ```bash
   cd ~/Documents/paas-net
   export K="-i .ssh-keys/paas_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
   vm() { ssh $K paas@10.10.10.$1 "${@:2}"; }      # uso: vm 11 'comando'   (11=db, 12=web, 13=k8s)
   export PATH=$PATH:/snap/bin
   ```
5. **Revisión rápida de todo** (≈40 s): una línea `OK` o `FALLA` por comprobación, en el orden de la rúbrica.
   Debe terminar con `Todo listo para la demostración`:
   ```bash
   ./scripts/revision-rapida.sh
   ```
   Si solo quieres los 7 servicios de Compose: `./scripts/check_services.py`.
6. Abrir en el navegador, con sesión iniciada en cada WordPress y en ownCloud:
   `https://wordpress.paasnet.lan` · `https://cms.paasnet.lan` · `https://cloud.paasnet.lan` · `https://git.paasnet.lan` ·
   `https://passnet-diego.duckdns.org`. No debe salir advertencia de certificado (la CA debe estar importada).

---

## Rubro 1 (20 %): base de datos, servidor web y CMS **sin contenedores**

**Qué se evalúa:** que la base de datos esté en un servidor distinto al del CMS, que el CMS use esa base
remota, que todo corra sin contenedores y que el sitio tenga HTTPS válido.

**Qué explicar**
- Son dos máquinas virtuales KVM: `db` (MySQL 8.0) y `web` (Apache + PHP + WordPress), creadas con un script y
  configuradas con **Ansible** (`ansible/site.yml`), sin instalar nada a mano.
- MySQL escucha en la IP de la red privada y el usuario `wp` **solo puede entrar desde la IP de `web`**.
- El certificado de Apache lo firmó **nuestra CA propia** (OpenSSL).

**Prueba**

```bash
# 1.1 Las máquinas virtuales (db, web y k8s en running)
virsh -c qemu:///system list

# 1.2 MySQL está solo en db: active y escuchando en 10.10.10.11:3306
vm 11 'systemctl is-active mysql; ss -ltn | grep 3306'

# 1.3 web NO tiene MySQL instalado: debe imprimir 0
vm 12 'dpkg -l mysql-server 2>/dev/null | grep -c "^ii"'

# 1.4 WordPress apunta a la base remota (DB_HOST = 10.10.10.11; no se muestra la clave)
vm 12 "sudo grep -E 'DB_(HOST|NAME|USER)' /var/www/wordpress/wp-config.php"

# 1.5 El usuario wp solo entra desde web (10.10.10.12); root solo desde localhost
vm 11 'sudo mysql -e "SELECT user,host FROM mysql.user WHERE user IN (\"wp\",\"root\")"'

# 1.6 El certificado lo emitió nuestra CA (emisor: PaaS.net Root CA)
echo | openssl s_client -connect wordpress.paasnet.lan:443 -servername wordpress.paasnet.lan 2>/dev/null | openssl x509 -noout -issuer -subject -enddate

# 1.8 Instalación reproducible: la segunda corrida debe terminar con changed=0
(cd ansible && ansible-playbook site.yml)
```

**En el navegador:** abrir `https://wordpress.paasnet.lan` (candado, certificado emitido por *PaaS.net Root CA*).
Después, **publicar una entrada nueva** y comprobar que quedó guardada en la base de **otra máquina**:

```bash
# 1.7 La entrada aparece en la base de datos de la VM db
vm 11 'sudo mysql -e "SELECT ID,post_title,post_date FROM wordpress.wp_posts WHERE post_type=\"post\" AND post_status=\"publish\" ORDER BY ID DESC LIMIT 5"'
```

---

## Rubro 2 (20 %): VPN con infraestructura como código

**Qué se evalúa:** servidor VPN en AWS, **TCP** y **TAP**, creado con IaC, y un cliente conectado.

**Qué explicar**
- **Terraform** crea en AWS la instancia, la IP elástica (98.94.149.10), el grupo de seguridad y la llave SSH.
  **Ansible** instala OpenVPN y genera los perfiles de cliente. Terraform = qué existe; Ansible = cómo está configurado.
- OpenVPN usa `proto tcp` y `dev tap`, `tls-crypt`, y certificados de cliente y servidor firmados por nuestra CA.
- La laptop recibe siempre la IP 10.9.0.10 (archivo `ccd` en el servidor).

**Prueba** (con la VPN conectada)

```bash
# 2.1 Lo que hay en AWS coincide con el código: debe decir "No changes"
(cd terraform && terraform plan)

# 2.2 Recursos que gestiona Terraform
(cd terraform && terraform state list)

# 2.3 El servidor es TCP + TAP (proto tcp, dev tap) y el servicio está active
ssh $K ubuntu@98.94.149.10 'grep -E "^(proto|dev|server|cipher)" /etc/openvpn/server/server.conf; systemctl is-active openvpn-server@server'

# 2.4 Cliente conectado por TAP: tap0 con 10.9.0.10/24
ip -br addr show tap0

# 2.5 El túnel responde
ping -c3 10.9.0.1

# 2.6 El tráfico sale por AWS: debe imprimir 98.94.149.10
curl -s https://ifconfig.me

# 2.7 El perfil del cliente es TCP + TAP
grep -E "^(dev|proto|remote) " clients/laptop.ovpn

# 2.8 Reproducible: la segunda corrida debe terminar con changed=0
(cd ansible && ansible-playbook -i inventory-vpn.ini vpn.yml)
```

**El teléfono usa TUN** (ya probado con un teléfono real; el profesor confirmó que TUN es válido y que TAP cuenta como extra). Hay un segundo servidor
OpenVPN en el 1195/tcp y `clients/phone.ovpn` está generado con `dev tun`. Para demostrarlo, conectar el teléfono con
ese perfil y abrir `https://ifconfig.me`: debe mostrar `98.94.149.10`. En AWS se ve el cliente conectado:

```bash
# 2.9 El servidor TUN está activo y el teléfono aparece conectado (interfaz tun0, red 10.9.1.0/24)
ssh $K ubuntu@98.94.149.10 'systemctl is-active openvpn-server@tun; ip -br addr show dev tun0; sudo journalctl -u openvpn-server@tun --no-pager -n 6 | cut -c1-140'
```

---

## Rubro 3 (10 %): CMS con Kubernetes

**Qué se evalúa:** un CMS desplegado en un clúster de Kubernetes.

**Qué explicar**
- k3s (Kubernetes certificado, de un solo nodo) en la VM `k8s`. MariaDB corre como **StatefulSet** y WordPress
  como **Deployment**, cada uno con su **disco persistente** (PVC). Las contraseñas están en **Secrets**, no en el repositorio.
- El **Ingress** (Traefik) sirve `cms.paasnet.lan` por HTTPS con un certificado de nuestra CA.
- Un nodo y una réplica: no hay alta disponibilidad, pero los pods se recuperan solos.

**Prueba**

```bash
# 3.1 El clúster y sus recursos (nodo Ready, pods Running, discos Bound, Ingress)
vm 13 'sudo k3s kubectl get nodes; sudo k3s kubectl -n cms get pods,pvc,svc,ingress'

# 3.2 Los Secrets existen (sin mostrar su contenido)
vm 13 'sudo k3s kubectl -n cms get secret'

# 3.4 Autorrecuperación: se borra el pod de WordPress y Kubernetes lo recrea solo (≈20 s)
vm 13 'sudo k3s kubectl -n cms delete pod -l app=wordpress'
vm 13 'sudo k3s kubectl -n cms get pods'

# 3.6 La entrada publicada está en MariaDB, DENTRO del clúster (otro pod, con disco propio)
vm 13 "sudo k3s kubectl -n cms exec mariadb-0 -- sh -c 'mariadb -uroot -p\"\$MARIADB_ROOT_PASSWORD\" -e \"SELECT ID,post_title,post_date FROM wordpress.wp_posts WHERE post_type=\\\"post\\\" AND post_status=\\\"publish\\\" ORDER BY ID DESC LIMIT 5\"'"
```

**En el navegador:** `https://cms.paasnet.lan` (candado y la entrada de ejemplo). Tras borrar el pod, recargar:
el sitio vuelve en unos 20 segundos y **la entrada sigue ahí**, porque los datos están en el disco persistente.

---

## Rubro 4 (10 %): acceso público al CMS con nombre de dominio

**Qué se evalúa:** que el CMS sea alcanzable desde Internet con un nombre de dominio.

**Qué explicar**
- `passnet-diego.duckdns.org` (DuckDNS) apunta a la IP fija de AWS. Ahí, **nginx** termina HTTPS con un
  certificado **real de Let's Encrypt** (renovación automática con `certbot`).
- nginx reenvía **por la VPN** a la laptop (10.9.0.10:8443); un puente en Python (`scripts/cms_forward.py`)
  lleva la conexión al CMS de Kubernetes. El salto interno también va cifrado y se valida con nuestra CA.
- Por eso la laptop debe estar **encendida, con la VPN conectada y el puente activo**.

**Prueba**

```bash
# 4.1 El nombre resuelve desde Internet: 98.94.149.10
dig +short passnet-diego.duckdns.org @8.8.8.8

# 4.2 Certificado público (emisor: Let's Encrypt)
echo | openssl s_client -connect passnet-diego.duckdns.org:443 -servername passnet-diego.duckdns.org 2>/dev/null | openssl x509 -noout -issuer -subject -enddate

# 4.4 La visita llegó de verdad: aparecen IP y navegador del teléfono
ssh $K ubuntu@98.94.149.10 "sudo tail -n 8 /var/log/nginx/access.log"

# 4.5 El puente está activo
systemctl --user is-active paasnet-cms-forward

# 4.6 Renovación automática del certificado
ssh $K ubuntu@98.94.149.10 'systemctl is-active certbot.timer; sudo certbot certificates | grep -E "Domains|Expiry"'
```

**4.3 Desde un teléfono:** abrir `https://passnet-diego.duckdns.org` en el celular (con wifi o datos): candado y el
sitio de Kubernetes. Luego correr el comando 4.4 para mostrar que esa visita quedó registrada en AWS.

---

## Rubro 5 (30 %): seis servicios con Docker Compose

**Qué se evalúa:** seis servicios distintos funcionando en contenedores, cada uno probado de verdad.

**Qué explicar**
- Un solo `docker-compose.yml` en una red propia (172.30.0.0/24), cada servicio con **IP fija**. Las claves se
  generan con `compose/init.sh` y viven en `compose/.env`, que no está en el repositorio.
- Los servicios: **servidor web HTTPS**, **DNS (BIND)**, **DHCP**, **ownCloud**, **correo (Postfix + Dovecot)**
  y **Schleuder** (lista de correo cifrada; cuenta como servicio aparte del correo, lo confirmó el profesor).

**Prueba.** Cada servicio se prueba con una acción real, no solo «el contenedor está arriba»:

```bash
# Todos los contenedores y su estado
docker compose -f compose/docker-compose.yml ps

# Web HTTPS: certificado de la CA y el puerto 80 redirige a HTTPS
./scripts/check_services.py www

# DNS: registros A, MX y PTR propios, y recursión
./scripts/check_services.py dns
dig +short @172.30.0.53 www.paasnet.lan
dig +short @172.30.0.53 -x 172.30.0.10
dig +short @172.30.0.53 MX paasnet.lan

# DHCP: un cliente nuevo pide y recibe IP del rango 172.30.0.100-150
./scripts/check_services.py dhcp

# ownCloud: login correcto = 200, clave mala = 401, detrás del proxy HTTPS
./scripts/check_services.py owncloud

# Correo: ana envía por 587 (STARTTLS) y beto lo lee por IMAPS
./scripts/check_services.py mail

# Schleuder: mensaje cifrado a la lista, re-cifrado a cada suscriptor; el texto plano se rechaza
./scripts/check_services.py schleuder
docker exec paas-schleuder schleuder-cli subscriptions list dev@lists.paasnet.lan

# Servicio EXTRA: servidor Git (Gitea). El script hace git push y git clone por HTTPS y compara el contenido
./scripts/check_services.py git

# Resumen: debe terminar con "7/7 servicios correctos" (los 6 del rubro + el extra)
./scripts/check_services.py
```

**En el navegador:** `https://www.paasnet.lan` (sitio con HTTPS), `https://cloud.paasnet.lan` (ownCloud con
usuario `admin`; subir un archivo y mostrarlo) y `https://git.paasnet.lan` (Gitea, extra; usuario `paasadmin`, clave
`GIT_ADMIN_PASSWORD` de `compose/.env`; crear un repositorio y mostrarlo).

---

## Rubro 6 (10 %): documentación

Tener abierto el PDF y poder señalar cada parte que pide el enunciado: introducción, ambiente de desarrollo,
diseño con el diagrama de red, instalación de cada servicio, actividades por estudiante con horas,
autoevaluación (incluye el reporte de commits y la rúbrica), lecciones aprendidas y bibliografía. El código
fuente de la documentación (Markdown) está en `docs/`. Historial de commits: `git log --oneline`.

---

## Si algo falla en vivo

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| El sitio público dice «CMS no disponible» o da 502 | La VPN no está conectada o el puente está apagado | Conectar la VPN; `systemctl --user restart paasnet-cms-forward` |
| `cms.paasnet.lan` no responde recién encendido | Traefik todavía arranca | Esperar 1 a 2 minutos y recargar |
| `ip addr show tap0` dice que no existe | La VPN no está conectada | Volver a ejecutar `sudo openvpn --config ...` (paso 0.2) |
| Las VMs no aparecen | `kvm_amd` no cargó | `sudo systemctl start paasnet-kvm.service` y `virsh -c qemu:///system start db web k8s` |
| El navegador avisa del certificado | La CA no está importada en el navegador | Importar `ca/ca.crt` como autoridad de confianza |
| `Failed to connect` a un nombre `.paasnet.lan` | Falta la línea en `/etc/hosts` | Ver `README.md` (resolución de nombres) |
| Las VMs se pausan | Disco lleno | `df -h /`; liberar espacio y `virsh -c qemu:///system resume <vm>` |

## Lo que **no** se implementó (decirlo con claridad si preguntan)

Windows Domain Controller, Linux Domain Controller (LDAP), FileServer en FreeBSD con jails (FTP, SMB y NFS),
LTSP, OpenStack y BigBlueButton. Motivo: no puntúan en ningún rubro de la rúbrica y habrían exigido máquinas
virtuales adicionales; el profesor aclaró que el FileServer va en FreeBSD con jails (no en Compose). La
decisión está documentada en la Introducción y en las limitaciones de la autoevaluación.
