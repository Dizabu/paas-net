# PaaS.net — Examen en Casa (IC-7602 Redes de Computadoras)

Infraestructura de servicios de red sobre una sola máquina física, con virtualización,
contenedores y Kubernetes. Grupo de 2.

## Estructura

| Carpeta | Contenido |
|---|---|
| `scripts/` | Preparación del host y creación de VMs |
| `infra/libvirt/` | Red virtual `paasnet` (10.10.10.0/24) |
| `ansible/` | Configuración de las VMs (MySQL, Apache, WordPress) y de la VPN |
| `terraform/` | Servidor VPN en AWS (instancia, IP fija, grupo de seguridad) |
| `compose/` | 6 servicios con Docker Compose: www (nginx HTTPS), DNS (BIND), DHCP, OwnCloud, correo, Schleuder |
| `k8s/` | Manifiestos de Kubernetes: WordPress + MariaDB + Ingress con HTTPS |
| `ca/` | Entidad certificadora propia con OpenSSL (HTTPS y VPN) |
| `docs/` | Documentación (entregable) |

## Red

| VM | IP | Servicio |
|---|---|---|
| `db`  | 10.10.10.11 | MySQL |
| `web` | 10.10.10.12 | Apache + PHP + WordPress (usa la BD de `db`) |
| `k8s` | 10.10.10.13 | k3s (Kubernetes): WordPress + MariaDB, Ingress Traefik con HTTPS |

Se usa 10.10.10.0/24 porque la LAN de la casa es 192.168.100.0/24.

## Rubro 1: BD, WebServer y CMS sin contenedores

```bash
sudo ./scripts/00-host-setup.sh      # una vez: KVM, libvirt, ansible
# cerrar sesion y volver a entrar (grupos libvirt/kvm)
./scripts/10-create-vms.sh           # crea las VMs db y web
./ca/setup-ca.sh                     # CA propia (las llaves no van al repo)
./ca/issue-cert.sh wordpress.paasnet.lan \
  "DNS:wordpress.paasnet.lan,DNS:web.paasnet.lan,IP:10.10.10.12"
cd ansible && ansible-playbook site.yml
```

Luego confiar en la CA y resolver el nombre en el cliente (ver `ca/README.md`, pasos 4)
y abrir https://wordpress.paasnet.lan para terminar el instalador de WordPress.

La CA se crea con `ca/setup-ca.sh` y el certificado con `ca/issue-cert.sh`; el playbook
solo copia el certificado ya emitido a la VM `web`.

## Estado

- [x] Estructura, red virtual, scripts de VMs, playbook Ansible
- [x] Host listo (KVM) y VMs `db` y `web` creadas
- [x] WordPress sirviendo contra MySQL remoto (falta terminar el instalador web y probar el sitio)
- [x] CA propia + HTTPS (ver `ca/README.md`; WordPress solo por https://wordpress.paasnet.lan)
- [x] VPN: código de Terraform y Ansible escrito; perfiles y certificados probados en local
- [x] VPN desplegada en AWS (Terraform + Ansible): servicio activo, TAP, puerto 1194/tcp abierto, NAT
- [x] VPN probada con la laptop (TCP + TAP): `curl ifconfig.me` devuelve la IP del servidor en AWS
- [ ] VPN en el teléfono (las apps móviles probablemente no soportan TAP; consultar al profesor)
- [x] Compose (6 de 6): nginx HTTPS + reverse proxy, BIND, dhcpd, OwnCloud (+MariaDB+Redis), correo, Schleuder; los 6 verificados con `scripts/check_services.py`
- [x] Kubernetes (k3s): WordPress + MariaDB con discos persistentes e Ingress HTTPS en https://cms.paasnet.lan; los pods se recuperan solos al borrarlos
- [x] Acceso público: https://passnet-diego.duckdns.org (DuckDNS + nginx + Let's Encrypt en AWS, por la VPN hasta el CMS en k8s)
- [ ] Instalador de WordPress (VM web y k8s), documentación

## Rubro 2: VPN con IaC

> Dos servidores OpenVPN en AWS: **TAP en el 1194/tcp** (laptop; el profesor lo cuenta como extra) y **TUN en el 1195/tcp** (teléfono: las apps móviles no soportan TAP). `clients/laptop.ovpn` es TAP y `clients/phone.ovpn` es TUN; ambos llevan llave privada y no están en git.

OpenVPN sobre **TCP** con interfaz **TAP**, en una instancia de AWS. Los clientes
(`laptop`, `phone`) salen a Internet por el servidor. Usa la misma CA del proyecto
(certificados de cliente y servidor firmados con `ca/issue-cert.sh`).

```bash
cd terraform && terraform init && terraform apply     # crea el servidor y escribe el inventario
cd ../ansible && ansible-playbook -i inventory-vpn.ini vpn.yml
# perfiles en clients/laptop.ovpn y clients/phone.ovpn
```

Detalles en `terraform/README.md`. Al terminar: `terraform destroy`.

## Rubro 5: servicios con Docker Compose

```bash
cd compose && ./init.sh && docker compose up -d --build   # contrasenas, certificados, cuentas de correo
./schleuder/setup-demo.sh                                 # llaves GPG de demo y la lista dev@lists.paasnet.lan
cd .. && ./scripts/check_services.py                      # prueba de punta a punta de cada servicio
```

Red `paasnet-compose` (172.30.0.0/24) con IP fija por servicio: www 172.30.0.10 (también
`cloud.paasnet.lan`, reverse proxy a OwnCloud), DNS .53, DHCP .67, OwnCloud .20, correo .25.
Schleuder 172.30.0.26. Las contraseñas están en `compose/.env` (no va al repo).

Notas aprendidas al montarlo:
- docker-mailserver solo aplica `postfix-main.cf` al **crear** el contenedor: tras cambiarlo hay
  que usar `docker compose up -d --force-recreate mail`, no `restart`.
- `schleuder-cli` compara la huella del certificado de su API como texto exacto: SHA-256 en
  hexadecimal, **minúsculas y sin dos puntos**.
- Schleuder cifra todo lo que *sale*, pero solo rechaza texto plano *entrante* si la lista tiene
  `receive_encrypted_only true` (lo fija `setup-demo.sh`).

## Rubro 3: CMS en Kubernetes

VM `k8s` con **k3s** (un nodo). WordPress y MariaDB corren en pods, con discos persistentes
(`local-path`) y un Ingress (Traefik) que termina TLS con un certificado de nuestra CA y
redirige HTTP a HTTPS. Las contraseñas viven en Secrets que crea Ansible (no están en el repo).

```bash
./scripts/10-create-vms.sh                 # crea la VM k8s (junto a db y web)
cd ansible && ansible-playbook k8s.yml     # instala k3s y despliega ../k8s/*.yaml
# nombre: cms.paasnet.lan (BIND en compose/dns); abrir https://cms.paasnet.lan
```

Demostración para la defensa (los pods se recrean solos):

```bash
ssh -i .ssh-keys/paas_ed25519 paas@10.10.10.13 'sudo k3s kubectl -n cms get pods,pvc,ingress'
ssh -i .ssh-keys/paas_ed25519 paas@10.10.10.13 'sudo k3s kubectl -n cms delete pod -l app=wordpress'
```

Notas: k3s instala Traefik y sus CRDs de forma asíncrona, por eso el playbook espera a que
exista `middlewares.traefik.io` antes de aplicar el Ingress. La instalación de k3s fue lenta
(la descarga tardó varios minutos).

## Espacio en disco: discard en las VMs

Los discos qcow2 solo crecen: cuando la VM borra archivos (apt, cachés), el archivo del host no
se encoge. Sin `discard`, `web` y `db` llegaron a ocupar 6-7 GB aunque dentro usaban ~2.5 GB, y
llenaron el disco del host (las VMs se pausaron). Solución: `driver.discard=unmap` en el disco
(ya está en `scripts/10-create-vms.sh`) y `sudo fstrim -v /` dentro de la VM. Ubuntu lo repite
cada semana con `fstrim.timer`. Para una VM ya creada: añadir `discard='unmap'` al `<driver>`
del disco con `virsh define`, reiniciarla y correr `fstrim`.

## Rubro 4: acceso público con nombre de dominio

```
Internet -> passnet-diego.duckdns.org -> AWS (nginx + Let's Encrypt) --VPN--> laptop 10.9.0.10:8443 --> CMS (k8s)
```

- **DuckDNS** apunta el dominio a la IP fija de AWS (Elastic IP).
- **nginx en AWS** termina HTTPS con un certificado real de Let's Encrypt (renovación automática con
  `certbot.timer`; hook que recarga nginx). El salto interno por la VPN también va cifrado y se valida
  con la CA propia (`proxy_ssl_verify on`).
- **La laptop** tiene IP fija en la VPN (10.9.0.10, archivo `ccd/laptop` del servidor) y ejecuta
  `scripts/cms_forward.py`, un puente TCP en Python que lleva el tráfico hasta el CMS (10.10.10.13:443).
- **WordPress** arma sus URLs con el nombre por el que llega el visitante (encabezado `X-Public-Host`),
  solo si está en la lista de permitidos (`cms.paasnet.lan`, `passnet-diego.duckdns.org`).

```bash
cd terraform && terraform apply                              # abre 80/443 en el grupo de seguridad
cd ../ansible && ansible-playbook -i inventory-vpn.ini vpn.yml      # IP fija de la laptop (ccd)
ansible-playbook k8s.yml                                            # URL dinamica en WordPress
ansible-playbook -i inventory-vpn.ini public.yml                    # nginx + certificado
mkdir -p ~/.config/systemd/user && cp scripts/paasnet-cms-forward.service ~/.config/systemd/user/
systemctl --user daemon-reload && systemctl --user enable --now paasnet-cms-forward
```

**Para que el acceso público funcione la laptop debe estar conectada a la VPN** y el puente activo;
si no, nginx responde "CMS no disponible". El token de DuckDNS va en `ansible/.secrets/duckdns_token`
(no está en el repo); sin él `public.yml` omite la actualización del registro.

Notas aprendidas:
- nginx 1.24 (Ubuntu 24.04) no conoce `http2 on;`; hay que usar `listen 443 ssl http2;`.
- Traefik reescribe `X-Forwarded-Host`, por eso se usa un encabezado propio (`X-Public-Host`).
- Una regla de grupo de seguridad de AWS no admite apóstrofos en la descripción.

## Después de reiniciar la laptop

Arrancan solos: la red `paasnet` y las VMs (`virsh autostart`), Docker y sus contenedores
(`restart: unless-stopped`) y el puente `cms_forward.py` (servicio de usuario, **al iniciar sesión**).
Dentro de las VMs, MySQL, Apache y k3s son servicios de systemd y levantan con ellas.

**Lo único manual es la VPN** de la laptop (necesita `sudo`). Hasta que se conecte, el acceso público
muestra «CMS no disponible». Dejar abierta una terminal con:

```bash
sudo openvpn --config ~/Documents/paas-net/clients/laptop.ovpn
```

Pasados 2-3 minutos del arranque, comprobar con `./scripts/check_services.py` y abriendo
https://passnet-diego.duckdns.org. Nota: con `kvm_amd` cargado, VirtualBox puede no arrancar sus VMs.

**KVM en el arranque.** En este equipo `/etc/modprobe.d/blacklist-kvm.conf` y `kvm.conf` ponen `kvm` y
`kvm_amd` en lista negra, y `systemd-modules-load` los omite (`deny-listed by kmod`). Por eso las VMs no
arrancaban tras reiniciar. Solucion sin tocar la lista negra: un servicio que ejecuta `modprobe kvm_amd`
antes de libvirt (`scripts/paasnet-kvm.service`):

```bash
sudo cp scripts/paasnet-kvm.service /etc/systemd/system/ && sudo systemctl daemon-reload && sudo systemctl enable paasnet-kvm.service
```

## Resolución de nombres y navegador

Los nombres `*.paasnet.lan` los resuelve el BIND del proyecto (172.30.0.53), pero la laptop no lo usa por
defecto; para abrir los sitios desde el navegador basta con agregarlos a `/etc/hosts`:

```bash
printf '10.10.10.12 wordpress.paasnet.lan\n10.10.10.13 cms.paasnet.lan\n172.30.0.10 www.paasnet.lan cloud.paasnet.lan\n172.30.0.25 mail.paasnet.lan\n' | sudo tee -a /etc/hosts
```

Para que el navegador no avise del certificado hay que confiar en la CA del proyecto (`ca/ca.crt`). El
sistema la usa tras `update-ca-certificates` (ver `docs/04-instalacion.md`), pero **Firefox tiene su propio
almacén**: *Ajustes → Privacidad y seguridad → Ver certificados → Autoridades → Importar*, y marcar
«confiar para identificar sitios web».

La guía para la defensa está en `docs/guia-defensa.md`.

## Servicio extra: servidor Git (Gitea)

Contenedor `paas-git` (172.30.0.30, Gitea con SQLite) publicado por el nginx de `www` como
`https://git.paasnet.lan`, con su propio certificado de la CA. Sin SSH ni registro público; el administrador
`paasadmin` usa `GIT_ADMIN_PASSWORD` de `compose/.env`.

```bash
cd compose && ./init.sh && docker compose up -d git www && docker restart paas-dns && ./git/setup-admin.sh
echo '172.30.0.10 git.paasnet.lan' | sudo tee -a /etc/hosts       # para el navegador
cd .. && ./scripts/check_services.py git                          # push + clone por HTTPS
```
