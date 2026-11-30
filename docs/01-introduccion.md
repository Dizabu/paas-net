# 1. Introducción

<!-- BORRADOR: el enunciado pide que esta sección esté redactada con palabras propias y discutida en el
     kick-off. Los estudiantes deben revisarla y reescribirla antes de entregar. -->

## 1.1 El problema

El examen en casa «PaaS.net» pide construir, en una sola máquina física, una red de servicios completa
y segura: lo que normalmente estaría repartido en varios servidores se reproduce con virtualización
(máquinas virtuales), contenedores y un clúster de Kubernetes, más un servidor en la nube (AWS) que
sirve de puerta de entrada pública. Los servicios cifrados necesitan certificados, así que además hay
que montar una entidad certificadora propia capaz de firmarlos. La instalación tiene que ser
reproducible: por eso se usa infraestructura como código (Terraform y Ansible) y scripts, en lugar de
instalar «a mano».

## 1.2 Qué se construyó

| Capa | Qué hay |
|---|---|
| Máquinas virtuales (KVM) | `db` (MySQL), `web` (Apache + PHP + WordPress), `k8s` (k3s) |
| Contenedores (Docker Compose) | nginx con HTTPS, BIND (DNS), dhcpd (DHCP), ownCloud, correo (Postfix + Dovecot) y Schleuder; **extra:** servidor Git (Gitea) |
| Kubernetes | WordPress + MariaDB con discos persistentes e Ingress HTTPS |
| Nube (AWS, con Terraform) | un servidor con IP fija: OpenVPN (TCP; TAP para la laptop y TUN para el teléfono) y nginx con certificado de Let's Encrypt |
| Seguridad | CA propia con OpenSSL (HTTPS, correo, Kubernetes y VPN), contraseñas fuera del repositorio |
| Dominio público | `passnet-diego.duckdns.org` hasta el CMS que corre en Kubernetes |

## 1.3 Alcance frente a la rúbrica

El enunciado lista muchos servicios que «se podrían ofrecer», pero la evaluación se reparte en seis
rubros. El trabajo se enfocó en ellos:

| Rubro de la rúbrica | Peso | Cómo se cumplió | Dónde |
|---|---:|---|---|
| Base de datos, servidor web y CMS **sin contenedores** | 20 % | MySQL en una VM, Apache + WordPress en otra, WordPress usa la base remota, con HTTPS | §4.3, §4.4 |
| VPN con IaC | 20 % | Terraform crea el servidor en AWS; Ansible instala OpenVPN (TCP + TAP) y genera los perfiles | §4.5 |
| CMS con Kubernetes | 10 % | k3s con WordPress + MariaDB, discos persistentes e Ingress | §4.6 |
| Acceso público al CMS con dominio | 10 % | DuckDNS + nginx + Let's Encrypt en AWS, por la VPN hasta el clúster | §4.8 |
| 6 servicios con Docker Compose | 30 % | nginx (web HTTPS), BIND, dhcpd, ownCloud, correo y Schleuder | §4.7 |
| Documentación | 10 % | este documento | — |

### Servicios que no se implementaron

No se implementaron el Windows Domain Controller, el Linux Domain Controller (LDAP), el FileServer
(FTP/SMB/NFS en FreeBSD con jails), LTSP, OpenStack ni BigBlueButton, y de los servicios «extra» solo se hizo el servidor Git (el profesor confirmó que cuenta como extra).
Motivo: el profesor indicó que el FileServer debe ir en FreeBSD con jails (no en Compose) y que, si se
hace LDAP, su sincronización con Active Directory es obligatoria. Esos dos servicios habrían exigido
máquinas virtuales adicionales (FreeBSD y Windows Server) y no puntúan en ninguno de los rubros de
Compose (el profesor indicó que el FileServer daría solo un valor extra pequeño), por lo que se priorizaron los rubros con peso. Ver las limitaciones en §6.3.
