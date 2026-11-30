# 4. Instalación de servicios

Todos los comandos se ejecutan desde la raíz del repositorio, salvo que se indique otra carpeta. El orden
importa: cada paso usa lo que dejó el anterior.

## 4.1 Preparar el anfitrión

Instala KVM, libvirt, `virt-install`, `cloud-localds` y Ansible, y carga el módulo `kvm_amd` (no estaba
cargado, por eso no existía `/dev/kvm`). Agrega al usuario a los grupos `libvirt` y `kvm`.

```bash
sudo ./scripts/00-host-setup.sh
# cerrar sesión y volver a entrar para que apliquen los grupos
ls -l /dev/kvm && virsh -c qemu:///system list --all      # verificación
```

## 4.2 Red virtual y máquinas virtuales

`scripts/10-create-vms.sh` define la red `paasnet` (`infra/libvirt/paasnet.xml`, con una reserva DHCP por
MAC para cada VM), descarga la imagen Ubuntu 24.04 «cloud» una sola vez, genera una llave SSH del
proyecto y crea tres VMs (`db` 1.5 GB, `web` 2 GB, `k8s` 3 GB; 2 vCPU cada una) con discos qcow2
delgados y `discard` activado.

```bash
./scripts/10-create-vms.sh
ssh -i .ssh-keys/paas_ed25519 paas@10.10.10.11     # db  (también .12 web, .13 k8s)
```

## 4.3 Entidad certificadora (OpenSSL)

El procedimiento completo, comando por comando, está en `ca/README.md`. En resumen:

```bash
./ca/setup-ca.sh                       # crea la CA: ca/ca.crt (público) y ca/private/ca.key (secreto)
./ca/issue-cert.sh wordpress.paasnet.lan \
  "DNS:wordpress.paasnet.lan,DNS:web.paasnet.lan,IP:10.10.10.12"
openssl verify -CAfile ca/ca.crt ca/issued/wordpress.paasnet.lan.crt      # debe decir: OK
```

`setup-ca.sh` ejecuta `openssl genpkey` (RSA 4096) y `openssl req -x509` con la extensión `v3_ca`.
`issue-cert.sh` genera la llave del servidor, una solicitud de firma (CSR) y la firma con `openssl ca`,
que registra cada certificado emitido. También emite certificados de **cliente** (`issue-cert.sh laptop - client`)
para la VPN. Para que el sistema confíe en la CA:

```bash
sudo cp ca/ca.crt /usr/local/share/ca-certificates/paasnet-ca.crt && sudo update-ca-certificates
echo "10.10.10.12 wordpress.paasnet.lan" | sudo tee -a /etc/hosts       # o usar el DNS propio
```

## 4.4 Base de datos, servidor web y CMS sin contenedores

El playbook `ansible/site.yml` configura las dos VMs:

```bash
cd ansible && ansible-playbook site.yml
```

**VM `db` (MySQL 8.0).** Instala `mysql-server` y `python3-pymysql`; escribe `zz-paas.cnf` para que MySQL
escuche en `10.10.10.11` (el nombre empieza con `zz-` porque `mysqld.cnf` de Ubuntu fija
`127.0.0.1` y el último archivo leído gana); crea la base `wordpress` y el usuario `wp@10.10.10.12`.

**VM `web` (Apache + PHP).** Instala Apache, PHP 8.3 y el cliente de MySQL; descarga WordPress 6.8 (versión fijada en `group_vars/all.yml`) a
`/var/www/wordpress`; genera `wp-config.php` apuntando a la base remota con sus claves únicas;
copia el certificado de la CA y la llave del servidor; activa `mod_ssl` y `mod_rewrite`; configura el
puerto 80 para redirigir a HTTPS y el 443 con TLS 1.2 y 1.3.

Las contraseñas se generan una sola vez con `lookup('password')` y quedan en `ansible/.secrets/`.

**Verificación:**

```bash
curl -s --cacert ca/ca.crt --resolve wordpress.paasnet.lan:443:10.10.10.12 -L \
  -o /dev/null -w "%{http_code} %{url_effective}\n" https://wordpress.paasnet.lan/
# 200 https://wordpress.paasnet.lan/wp-admin/install.php
ssh -i .ssh-keys/paas_ed25519 paas@10.10.10.12 \
  "mysql -h 10.10.10.11 -u wp -p'<clave>' -e 'SHOW DATABASES'"     # la web ve la base remota
```

Después se completa el instalador de WordPress en el navegador (título, usuario y contraseña de administrador).

## 4.5 VPN con infraestructura como código

**Terraform** crea en AWS (región `us-east-1`) una instancia Ubuntu 24.04 `t3.micro`, una IP elástica, un
grupo de seguridad (TCP 1194 para la VPN, 80 y 443 para el sitio, 22 para SSH) y la llave SSH, y escribe
`ansible/inventory-vpn.ini`. Requiere las credenciales de AWS configuradas con `aws configure`.

```bash
cd terraform && terraform init && terraform plan -out=tfplan && terraform apply tfplan
```

**Ansible** (`ansible/vpn.yml`) hace tres cosas: (1) emite en la laptop los certificados del servidor y de
los clientes con la CA propia; (2) instala OpenVPN en AWS con **TCP**, interfaz **TAP**, `tls-crypt`,
AES-256-GCM, la red 10.9.0.0/24, reenvío de paquetes y NAT; y (3) genera los perfiles
`clients/laptop.ovpn` y `clients/phone.ovpn` con los certificados incluidos. Al cliente `laptop` le da
la IP fija 10.9.0.10 (archivo `ccd`).

**Segundo servidor, con TUN, para el teléfono.** Las aplicaciones móviles de OpenVPN solo soportan TUN, y el
profesor confirmó que TUN es válido y que TAP cuenta como extra. Por eso hay dos instancias: `openvpn-server@server`
(TAP, 1194/tcp, red 10.9.0.0/24, laptop) y `openvpn-server@tun` (TUN, 1195/tcp, red 10.9.1.0/24, teléfono), con
las mismas credenciales y su propio NAT. `clients/phone.ovpn` se genera con `dev tun` y puerto 1195. El perfil
lleva la llave privada del cliente: se pasa al teléfono por un medio controlado (cable) y nunca a git.

```bash
cd ansible && ansible-playbook -i inventory-vpn.ini vpn.yml
sudo openvpn --config ~/Documents/paas-net/clients/laptop.ovpn
curl -s https://ifconfig.me          # debe mostrar 98.94.149.10 (la IP de AWS)
```

Para borrar todo en AWS al terminar: `cd terraform && terraform destroy`.

## 4.6 CMS en Kubernetes (k3s)

```bash
cd ansible && ansible-playbook k8s.yml
```

El playbook emite el certificado `cms.paasnet.lan`, instala k3s en la VM `k8s` (sin `metrics-server`),
espera a que el nodo esté `Ready`, crea los Secrets (credenciales de la base y certificado TLS), espera
a que k3s registre los CRDs de Traefik y aplica los manifiestos de `k8s/`:

| Manifiesto | Contenido |
|---|---|
| `00-namespace.yaml` | Namespace `cms` |
| `10-mariadb.yaml` | MariaDB 10.11 como StatefulSet con disco de 1 GB y Service sin IP (`headless`) |
| `20-wordpress.yaml` | WordPress 6 como Deployment con disco de 1 GB y Service |
| `30-ingress.yaml` | Ingress de Traefik para `cms.paasnet.lan` con TLS y redirección de HTTP a HTTPS |

```bash
ssh -i .ssh-keys/paas_ed25519 paas@10.10.10.13 'sudo k3s kubectl -n cms get pods,pvc,ingress'
# recuperación automática: se borra un pod y Kubernetes lo recrea en segundos
ssh -i .ssh-keys/paas_ed25519 paas@10.10.10.13 'sudo k3s kubectl -n cms delete pod -l app=wordpress'
curl -s --cacert ca/ca.crt --resolve cms.paasnet.lan:443:10.10.10.13 -L \
  -o /dev/null -w "%{http_code}\n" https://cms.paasnet.lan/
```

## 4.7 Servicios con Docker Compose

```bash
cd compose
./init.sh                       # genera .env (contraseñas), certificados y cuentas de correo
docker compose up -d --build
./schleuder/setup-demo.sh       # llaves GPG de demostración y la lista dev@lists.paasnet.lan
cd .. && ./scripts/check_services.py      # prueba de punta a punta de los 6 servicios
```

| Servicio | Imagen | Qué se configuró |
|---|---|---|
| **www** (servidor web HTTPS) | `nginx` | Puerto 80 → 443 con TLS 1.2/1.3 y certificado de la CA; sitio estático en `www.paasnet.lan`; proxy inverso de `cloud.paasnet.lan` hacia ownCloud |
| **dns** (BIND) | `debian:trixie-slim` + `bind9` | Zona directa `paasnet.lan` (A, MX, NS) y zona inversa 172.30.0.0/24; recursión solo para las redes propias, con reenvío a 1.1.1.1 y 9.9.9.9 |
| **dhcp** (dhcpd) | `debian:trixie-slim` + `isc-dhcp-server` | Rango 172.30.0.100–150, puerta de enlace, DNS (nuestro BIND) y dominio `paasnet.lan` |
| **owncloud** | `owncloud/server:10.15` | Con MariaDB 10.11 y Redis 7; detrás del proxy HTTPS de nginx; el administrador y las claves vienen de `.env` |
| **mail** | `docker-mailserver:15` | Dominio `paasnet.lan`; cuentas `admin`, `ana`, `beto`; TLS con certificado de la CA; sin antivirus ni antispam; SMTP 25/587/465 e IMAP 143/993 |
| **schleuder** | `debian:trixie-slim` + `schleuder` + `postfix` | Postfix recibe `@lists.paasnet.lan` y lo pasa a Schleuder; el servidor de correo envía ese dominio a Schleuder; la lista `dev@lists.paasnet.lan` solo acepta correo cifrado |

Detalles de la configuración de Schleuder: `schleuder/entrypoint.sh` crea la clave de la API y la deja
registrada para `schleuder-cli` (la huella del certificado debe escribirse en hexadecimal, en minúsculas y
sin dos puntos); `mail/config/postfix-main.cf` y `postfix-transport.cf` indican al servidor de correo que
el dominio `lists.paasnet.lan` se entrega a Schleuder. Después de cambiar `postfix-main.cf` hay que
**recrear** el contenedor (`docker compose up -d --force-recreate mail`); un simple `restart` no lo aplica.

**Verificación.** `scripts/check_services.py` (Python, solo biblioteca estándar) hace lo que haría un cliente real:

| Prueba | Qué comprueba |
|---|---|
| `dns` | Registros A, MX y PTR propios, y resolución de un nombre externo |
| `www` | Certificado válido de la CA, redirección del puerto 80 |
| `owncloud` | Estado instalado, login correcto (200) y clave errónea (401) por el proxy |
| `dhcp` | Un cliente nuevo obtiene IP por difusión |
| `mail` | `ana` envía por 587 (STARTTLS + login) y `beto` lo lee por IMAPS |
| `schleuder` | `ana` cifra para la lista y `beto` recibe la copia re-cifrada y la descifra; un mensaje sin cifrar es rechazado |

### Servicio extra: servidor Git (Gitea)

`compose/init.sh` emite un certificado propio para `git.paasnet.lan` y agrega `GIT_ADMIN_PASSWORD` a `.env`;
el servicio `git` (Gitea con SQLite, sin SSH ni registro público) queda detrás del nginx de `www`. El
administrador `paasadmin` se crea con `compose/git/setup-admin.sh`.

```bash
cd compose && ./init.sh && docker compose up -d git www && docker restart paas-dns && ./git/setup-admin.sh
./../scripts/check_services.py git        # git push + git clone por HTTPS y comparación del contenido
```

## 4.8 Acceso público con dominio (DuckDNS)

Requisitos: cuenta y subdominio de DuckDNS, el servidor de AWS y la VPN activos, y los puertos 80/443
abiertos en el grupo de seguridad (ya incluidos en `terraform/main.tf`).

```bash
cd terraform && terraform apply                                       # abre 80 y 443
cd ../ansible && ansible-playbook -i inventory-vpn.ini vpn.yml        # IP fija de la laptop en la VPN
ansible-playbook k8s.yml                                              # WordPress arma URLs con el nombre público
ansible-playbook -i inventory-vpn.ini public.yml                      # nginx + certificado de Let's Encrypt
mkdir -p ~/.config/systemd/user && cp ../scripts/paasnet-cms-forward.service ~/.config/systemd/user/
systemctl --user daemon-reload && systemctl --user enable --now paasnet-cms-forward
```

`public.yml` actualiza el registro de DuckDNS (si existe el token en `ansible/.secrets/duckdns_token`),
instala nginx y certbot en AWS, pide el certificado con el método `webroot` y arma el bloque HTTPS que
reenvía por la VPN. El certificado se renueva solo (`certbot.timer`) y un gancho recarga nginx.

```bash
curl -sSL -o /dev/null -w "%{http_code} %{url_effective}\n" https://passnet-diego.duckdns.org/
# 200 https://passnet-diego.duckdns.org/wp-admin/install.php
```

**Importante:** el acceso público funciona solo mientras la laptop esté encendida, conectada a la VPN y con
el puente `cms_forward.py` activo. Si el puente está apagado, nginx muestra «CMS no disponible».
