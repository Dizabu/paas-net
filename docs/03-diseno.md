# 3. Diseño

## 3.1 Diagrama de la red

![Diagrama de la red de PaaS.net](figuras/red.svg)

Todo corre en una sola laptop salvo el servidor de AWS. Hay tres redes privadas y una pública:

| Red | Rango | Qué contiene | Por qué ese rango |
|---|---|---|---|
| libvirt `paasnet` (NAT) | 10.10.10.0/24 | VMs `db`, `web`, `k8s` | No choca con la LAN de la casa (192.168.100.0/24) ni con la red por defecto de libvirt (192.168.122.0/24) |
| Docker `paasnet-compose` | 172.30.0.0/24 | los 6 servicios de Compose y el servicio extra (Git) | Fuera de los rangos que Docker ya usaba (172.17–172.20) |
| VPN (TAP) | 10.9.0.0/24 | servidor de AWS (10.9.0.1) y la laptop (10.9.0.10) |
| VPN (TUN) | 10.9.1.0/24 | segundo servidor OpenVPN, para el teléfono | Rango propio, sin solaparse con las anteriores |
| Pública | IP elástica 98.94.149.10 | servidor de AWS | IP fija para que el dominio no cambie |

### Direcciones

| Nombre | IP | Servicio |
|---|---|---|
| `db.paasnet.lan` | 10.10.10.11 | MySQL |
| `web.paasnet.lan`, `wordpress.paasnet.lan` | 10.10.10.12 | Apache + WordPress |
| `cms.paasnet.lan` | 10.10.10.13 | WordPress en Kubernetes |
| `www.paasnet.lan`, `cloud.paasnet.lan` | 172.30.0.10 | nginx (sitio y proxy a ownCloud) |
| `ns1.paasnet.lan` | 172.30.0.53 | BIND |
| — | 172.30.0.67 | dhcpd |
| — | 172.30.0.20 / .21 / .22 | ownCloud / MariaDB / Redis |
| `mail.paasnet.lan` | 172.30.0.25 | Postfix + Dovecot |
| `git.paasnet.lan` | 172.30.0.30 (por nginx, 172.30.0.10) | Gitea (servicio extra) |
| `lists.paasnet.lan` | 172.30.0.26 | Schleuder |
| `passnet-diego.duckdns.org` | 98.94.149.10 | acceso público al CMS |

## 3.2 Decisiones de diseño

### Virtualización: KVM con imágenes «cloud» y discos delgados

Se eligió KVM/libvirt (y no VirtualBox, que también estaba instalado) porque se controla por línea de
comandos y se puede automatizar con un script. Las VMs nacen de una imagen oficial de Ubuntu 24.04
«cloud» con **cloud-init**, que crea un usuario con la llave SSH del proyecto. Cada disco es un qcow2
«delgado» que apunta a una imagen base compartida, así que ocupa solo lo que se escribe. Se activó
`discard` para que el anfitrión recupere el espacio que la VM libera (ver §7).

### Una sola entidad certificadora para todo

Se creó una CA raíz con OpenSSL (RSA 4096, `pathlen:0`, es decir, no puede crear CAs intermedias).
Firma los certificados de Apache, nginx, el correo, Kubernetes y los de la VPN (servidor y clientes).
Cada certificado de servidor lleva `subjectAltName`, porque los navegadores modernos ignoran el nombre
común. La llave de la CA queda en la máquina del administrador y **nunca** viaja a los servidores:
a cada servidor solo llegan su certificado, su llave y el certificado público de la CA.

### Terraform para la infraestructura, Ansible para la configuración

Terraform solo crea lo que existe en AWS (instancia, IP elástica, grupo de seguridad, llave SSH) y
escribe el inventario de Ansible con la IP real. Ansible instala y configura el software. Esa
separación permite destruir y recrear el servidor sin tocar nada a mano. Los playbooks son
idempotentes: una segunda ejecución da `changed=0`.

### Base de datos separada del servidor web

El enunciado prohíbe que la base de datos esté en el mismo servidor que el CMS. MySQL vive en la VM
`db` y escucha en su IP de la red privada. Se crea un usuario `wp` que **solo puede conectarse desde la
IP de la VM `web`**, de modo que ni siquiera `root` es accesible desde la red.

### Contenedores con IP fija en una red propia

El anfitrión ya usaba los puertos 53, 8000 y 8080, así que publicar puertos habría provocado
conflictos. En su lugar, cada servicio tiene una IP fija en una red de Docker dedicada, y el anfitrión
llega a ellas directamente. Un solo certificado cubre `www` y `cloud`, porque nginx atiende ambos
nombres y hace de proxy inverso hacia ownCloud.

### Kubernetes: k3s de un nodo

Se usó k3s: es Kubernetes real (certificado por la CNCF) pero liviano, y trae Traefik (Ingress) y un
provisionador de discos (`local-path`). MariaDB corre como StatefulSet y WordPress como Deployment, cada
uno con su disco persistente. Las contraseñas están en Secrets que crea Ansible; no están en el
repositorio. Un solo nodo y una réplica significan que no hay alta disponibilidad, pero los pods se
recuperan solos si se borran.

### Acceso público: AWS como puerta de entrada

No se sabía si el proveedor de internet de la casa permite abrir puertos (CGNAT), así que el tráfico
público entra por el servidor de AWS, que ya tiene IP fija:

1. DuckDNS apunta `passnet-diego.duckdns.org` a la IP de AWS.
2. nginx en AWS termina HTTPS con un certificado real de Let's Encrypt (cualquier navegador lo acepta).
3. nginx reenvía por la VPN a la laptop (10.9.0.10:8443), que tiene IP fija gracias a un archivo
   `ccd` en el servidor OpenVPN.
4. Un puente en Python (`cms_forward.py`) lleva la conexión hasta el CMS (10.10.10.13:443).
5. El salto interno también va cifrado, y nginx lo valida con la CA propia (`proxy_ssl_verify on`).

WordPress arma sus direcciones con el nombre por el que llegó el visitante, pero solo si está en una
lista de permitidos; así un encabezado falso no puede cambiar las URLs.

### Qué servicios se eligieron para Compose y por qué

Se eligieron los seis que no exigen máquinas adicionales y cuya demostración es verificable:
servidor web con HTTPS, DNS, DHCP, ownCloud, correo y Schleuder. Schleuder cuenta como servicio
aparte del correo, según confirmó el profesor.

## 3.3 Medidas de seguridad

| Medida | Dónde |
|---|---|
| Contraseñas y llaves fuera del repositorio (`.gitignore`) | `compose/.env`, `ansible/.secrets/`, `ca/private/`, `*.key`, `clients/` |
| Permisos 600 en llaves privadas | CA, servidores, perfiles `.ovpn` |
| TLS 1.2 y 1.3 solamente | Apache, nginx |
| VPN con autenticación por certificado y `tls-crypt` | OpenVPN |
| Usuario de base de datos limitado a una IP | MySQL |
| Resolutor DNS recursivo solo para redes propias (no es un resolutor abierto) | BIND |
| La lista de Schleuder solo acepta correo cifrado | `receive_encrypted_only` |
| SSH solo con llave | VMs y servidor de AWS |
