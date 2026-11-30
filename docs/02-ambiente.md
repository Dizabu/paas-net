# 2. Ambiente de desarrollo

## 2.1 Máquina física

| Elemento | Valor |
|---|---|
| Equipo | HP Pavilion Laptop 15-eh1xxx |
| Procesador | AMD Ryzen 5 5500U (6 núcleos, 12 hilos, con virtualización AMD-V) |
| Memoria | 18 GB de RAM |
| Disco | NVMe de 183 GB (el espacio libre fue la restricción principal del proyecto) |
| Sistema operativo | Ubuntu 24.04.4 LTS, kernel 7.0.0-43 |

## 2.2 Herramientas

| Herramienta | Versión | Para qué se usó |
|---|---|---|
| QEMU / KVM | 8.2.2 | Virtualización con aceleración por hardware |
| libvirt | 10.0.0 | Redes y máquinas virtuales (`virsh`, `virt-install`) |
| cloud-init | imagen Ubuntu 24.04 «cloud» | Crear usuario y llave SSH en cada VM al primer arranque |
| Docker / Docker Compose | 29.5.2 / v5.1.4 | Contenedores de los 6 servicios |
| k3s | v1.37.2+k3s1 | Kubernetes de un nodo (Traefik y `local-path` incluidos) |
| Terraform | 1.17.2 | Infraestructura en AWS |
| AWS CLI | 2.35.21 | Credenciales y consultas a AWS |
| Ansible | core 2.16.3 | Configuración de las VMs y del servidor VPN |
| OpenSSL | 3.0.13 | Entidad certificadora propia |
| OpenVPN | 2.6.19 | VPN (servidor en AWS, cliente en la laptop) |
| GnuPG | 2.4.4 | Llaves de las pruebas de Schleuder |
| Python | 3.12.3 | Scripts de verificación y puente (solo biblioteca estándar) |
| Git | 2.43.0 | Control de versiones |

## 2.3 Software de los servicios

| Servicio | Software y versión |
|---|---|
| VM `db` | MySQL 8.0.46 |
| VM `web` | Apache 2.4.58, PHP 8.3.6, WordPress 7.1.5 (Ansible instala la 6.8; el actualizador automático la subió el 27-nov y luego se desactivó) |
| Kubernetes | MariaDB 10.11, WordPress 6 (imagen `wordpress:6-apache`), Traefik 3.7 |
| Servidor AWS | Ubuntu 24.04, OpenVPN 2.6.19, nginx 1.24.0, certbot 2.9.0 |
| `www` | nginx 1.31 |
| `dns` | BIND 9.20.30 (sobre `debian:trixie-slim`) |
| `dhcp` | ISC dhcpd 4.4.3-P1 (sobre `debian:trixie-slim`) |
| `owncloud` | ownCloud 10.15.3, MariaDB 10.11, Redis 7 |
| `mail` | docker-mailserver 15 (Postfix 3.7, Dovecot 2.3.19) |
| `schleuder` | Schleuder 5.0.1 y Postfix 3.10 (sobre `debian:trixie-slim`) |
| `git` (extra) | Gitea 1.27.3 con SQLite (imagen `gitea/gitea:1`) |

## 2.4 Estructura del repositorio

```
paas-net/
├── scripts/      preparación del host, creación de VMs, check_services.py, cms_forward.py
├── infra/        red virtual de libvirt
├── ca/           entidad certificadora (OpenSSL)
├── ansible/      site.yml (db + web), vpn.yml, k8s.yml, public.yml, plantillas
├── terraform/    servidor de AWS (instancia, IP elástica, grupo de seguridad)
├── k8s/          manifiestos de Kubernetes
├── compose/      docker-compose.yml y la configuración de cada servicio
└── docs/         esta documentación (Markdown) y el diagrama de red
```
