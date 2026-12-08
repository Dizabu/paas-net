# Preguntas probables: Terraform, AWS, direcciones IP y la CA

Para repasar antes de la defensa. Cada pregunta trae una **respuesta corta** (lo que se dice en voz alta) y, cuando
hay, el **archivo o comando** que la respalda. Los datos están verificados contra `terraform/`, `ca/` y
`ansible/vpn.yml`. Este archivo es de estudio; no forma parte del PDF.

---

## A. Terraform

**¿Qué es Terraform y qué problema resuelve?**
Una herramienta de infraestructura como código: se describe en archivos `.tf` lo que debe existir (en este caso en AWS)
y Terraform lo crea, lo cambia o lo destruye para que la realidad coincida con el código. Es **declarativo**: se dice
*qué* se quiere, no los pasos.

**¿Qué crea exactamente su Terraform?** (`terraform/main.tf`)
1. `aws_key_pair`: sube la llave pública SSH del proyecto.
2. `aws_security_group`: el firewall de la instancia.
3. `aws_instance`: Ubuntu 24.04, `t3.micro`, disco gp3 de 8 GB.
4. `aws_eip`: la IP elástica (fija) asociada a la instancia.
5. `local_file`: escribe `ansible/inventory-vpn.ini` con la IP real, para que Ansible sepa a dónde conectarse.

**¿Terraform o Ansible: quién hace qué?**
Terraform = **qué existe** (servidor, IP, firewall). Ansible = **cómo está configurado** (OpenVPN, nginx, certificados).
Se conectan por el inventario que Terraform genera.

**¿Cuáles son los archivos y para qué sirve cada uno?**

| Archivo | Contenido |
|---|---|
| `versions.tf` | Versión mínima de Terraform (≥ 1.5), proveedores `aws` y `local`, región y etiquetas por defecto (`Project`, `ManagedBy`) |
| `variables.tf` | Parámetros: `region` (us-east-1), `instance_type` (t3.micro), `ssh_public_key_path`, `admin_cidr`, `vpn_port` (1194), `vpn_tun_port` (1195) |
| `main.tf` | Los recursos |
| `outputs.tf` | Imprime `vpn_public_ip` y el comando `ssh` |

**¿Qué es un `data` y qué un `resource`?**
`resource` = algo que Terraform **crea y administra**. `data` = algo que **ya existe** y solo se consulta. Aquí `data
"aws_ami"` busca la imagen oficial de Ubuntu 24.04 (publicada por Canonical, ID de dueño `099720109477`) y `data
"aws_vpc"` toma la VPC por defecto de la cuenta.

**¿Qué hacen `init`, `plan`, `apply` y `destroy`?**
- `init`: descarga los proveedores (`aws`, `local`).
- `plan`: compara el código con lo que hay y **muestra** los cambios sin tocar nada.
- `apply`: ejecuta esos cambios.
- `destroy`: borra todo lo que Terraform creó (se hace al terminar para no pagar).

**¿Para qué sirve el estado (`terraform.tfstate`)?**
Es el registro de qué recursos reales corresponden a cada bloque del código. Sin él, Terraform no sabría qué ya creó.
Aquí es **local** y está en `.gitignore` porque puede contener datos sensibles. *Limitación honesta:* no hay backend
remoto (S3), así que el estado vive solo en la laptop; en equipo real se guardaría en S3 con bloqueo.

**¿Cómo sabe que lo que hay en AWS coincide con el código?**
`terraform plan` debe decir **"No changes"**. Es la prueba que se muestra en la defensa.

**¿Es idempotente?**
Sí: correr `apply` dos veces seguidas no cambia nada la segunda vez, porque el estado ya coincide con el código.

**¿Qué hace `ignore_changes = [ami]`? ¿Por qué está?**
La AMI se pide con `most_recent = true`, así que cuando Canonical publica una imagen nueva, el `plan` cambiaría la AMI y
**obligaría a recrear la instancia** (se perderían nginx, el certificado y la VPN). Con `ignore_changes` se conserva el
servidor ya creado; la AMI solo cuenta al crear uno nuevo. (Fue un problema real que tuvimos.)

**¿Cómo manejan las credenciales de AWS?**
Con variables de entorno (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) o `aws configure`; **nunca en el código ni en el
repositorio**. La llave SSH privada (`.ssh-keys/`) y el estado también están en `.gitignore`.

**¿Qué pasa si borran la instancia a mano en la consola de AWS?**
`terraform plan` detecta que falta y propone recrearla; `apply` la vuelve a crear. Después hay que correr `ansible-playbook`
otra vez para reinstalar OpenVPN. (La IP elástica sigue siendo la misma si no se destruyó.)

**¿Qué hace el recurso `local_file`?**
Genera `ansible/inventory-vpn.ini` con la IP elástica real, el usuario `ubuntu`, la llave y los puertos. Está en
`.gitignore` porque cambia en cada despliegue.

---

## B. AWS

**¿Qué servicios de AWS usan?**
EC2 (la instancia), Elastic IP, Security Group, Key Pair, y la VPC por defecto. Nada más; es la parte mínima.

**¿Por qué `t3.micro` y por qué `us-east-1`?**
Una VPN de uso personal casi no consume CPU; `t3.micro` entra en la capa gratuita de una cuenta nueva y cuesta
centavos al día. `us-east-1` (Virginia) es la región por defecto y la más barata. Ambos son variables: se cambian sin tocar el código.

**¿Qué es un Security Group y qué reglas tiene el suyo?**
Un firewall con estado a nivel de la instancia. Reglas de **entrada**:

| Puerto | Para qué | Origen |
|---|---|---|
| 1194/tcp | OpenVPN TAP (laptop) | 0.0.0.0/0 |
| 1195/tcp | OpenVPN TUN (teléfono) | 0.0.0.0/0 |
| 80/tcp | Let's Encrypt valida el dominio y redirige a HTTPS | 0.0.0.0/0 |
| 443/tcp | CMS público | 0.0.0.0/0 |
| 22/tcp | SSH para Ansible | `var.admin_cidr` |

Salida: todo permitido (los clientes VPN salen a Internet por aquí).

**¿Por qué SSH está abierto a todo el mundo?**
Es el punto débil que conviene decir antes de que pregunten. `admin_cidr` vale `0.0.0.0/0` por defecto; solo entra quien
tenga la llave privada (no hay contraseñas), pero lo ideal es poner `"x.x.x.x/32"` con la IP de quien administra. Se dejó
abierto porque la IP de casa cambia. Mejora: cambiar `admin_cidr` y correr `apply`.

**¿Qué es `source_dest_check = false` y por qué es obligatorio?**
Por defecto AWS descarta los paquetes cuya IP de origen o destino no es la de la instancia. Como el servidor **reenvía
tráfico de los clientes VPN** (10.9.0.x) hacia Internet, hay que desactivar esa comprobación; si no, la VPN conecta pero no
hay Internet.

**¿Qué diferencia hay entre IP pública normal e IP elástica?**
La IP pública normal **cambia** cada vez que la instancia se apaga y se enciende. La **elástica** es fija y propia de la
cuenta hasta que se libera. Se necesita fija porque los perfiles `.ovpn` y el dominio de DuckDNS apuntan a ella
(**98.94.149.10**).

**¿Cuánto cuesta y cómo evitan sorpresas?**
La instancia y la IPv4 pública se cobran por hora (centavos al día; capa gratuita 12 meses en cuentas nuevas). Al terminar:
`terraform destroy` borra todo.

**¿Cómo entra Ansible al servidor?**
Por SSH como `ubuntu` con la llave del proyecto, cuya parte pública subió Terraform (`aws_key_pair`).

**¿Qué hace `default_tags`?**
Pone `Project=paas-net` y `ManagedBy=terraform` a todos los recursos, para identificarlos en la consola y saber que no
se deben editar a mano.

---

## C. Direcciones IP, redes y NAT

**Resumen de redes (aprenderlo de memoria)**

| Red | Rango | Qué hay | Por qué ese rango |
|---|---|---|---|
| LAN de la casa | 192.168.100.0/24 | Router, laptop | Ya existía |
| libvirt `paasnet` (NAT) | 10.10.10.0/24 | `db` .11, `web` .12, `k8s` .13 | No choca con la LAN (192.168.100.x) ni con la red por defecto de libvirt (192.168.122.x) |
| Docker `paasnet-compose` | 172.30.0.0/24 | www .10, DNS .53, DHCP .67, ownCloud .20, correo .25, Schleuder .26, Git .30 | Fuera de los rangos que Docker ya usaba (172.17 a 172.20) |
| VPN TAP | 10.9.0.0/24 | servidor AWS .1, laptop .10 | Rango propio |
| VPN TUN | 10.9.1.0/24 | teléfono (10.9.1.2) | Rango propio, sin solaparse |
| Pública | 98.94.149.10 | Elastic IP de AWS | Fija |

**¿Qué es una IP privada? ¿Cuáles son los rangos?**
Direcciones reservadas que no se enrutan en Internet (RFC 1918): `10.0.0.0/8`, `172.16.0.0/12` y `192.168.0.0/16`.
Todas nuestras redes internas están dentro de esos rangos; **la única IP pública es la de AWS**.

**¿Qué significa `/24`?**
Máscara `255.255.255.0`: los primeros 24 bits son la red y los últimos 8 son hosts, o sea 254 direcciones útiles
(.1 a .254). En el DHCP, el rango repartido es .100 a .150.

**¿Por qué no usaron 192.168.x.x para las VMs?**
Para **evitar solapamientos**: la casa usa 192.168.100.0/24 y libvirt 192.168.122.0/24. Si dos redes comparten rango, el
sistema no sabe por dónde enrutar.

**¿Qué es NAT y dónde lo usan?** (tres lugares)
1. **libvirt** hace NAT para que las VMs (10.10.10.x) salgan a Internet con la IP de la laptop.
2. **Docker** igual con los contenedores (172.30.0.x).
3. **AWS (iptables `MASQUERADE`)**: los clientes VPN salen a Internet con la IP de AWS. Por eso `curl ifconfig.me`
   muestra 98.94.149.10. Requiere `net.ipv4.ip_forward=1` y `source_dest_check = false`.

**¿Por qué la laptop siempre tiene 10.9.0.10?**
Por el archivo `/etc/openvpn/ccd/laptop` (`ifconfig-push 10.9.0.10 255.255.255.0`): el nombre del archivo es el CN del
certificado del cliente. AWS necesita saber siempre dónde está la laptop para mandarle el tráfico del CMS (rubro 4).

**¿Qué hace `redirect-gateway def1 bypass-dhcp`?**
Hace que **todo** el tráfico del cliente salga por la VPN. `def1` lo logra con dos rutas más específicas (/1) en vez de
reemplazar la ruta por defecto, así no se rompe la conexión al propio servidor VPN.

**¿Qué IP ve un sitio cuando navegan por la VPN?**
La de AWS (98.94.149.10), no la de casa.

**¿Cómo resuelven los nombres `*.paasnet.lan`?**
BIND (172.30.0.53) es autoritativo de `paasnet.lan`, pero la laptop no lo usa por defecto, así que para el navegador se
agregan los nombres a `/etc/hosts`. Los nombres públicos usan DuckDNS (`passnet-diego.duckdns.org` → 98.94.149.10).

**¿Por qué no abrieron puertos en la casa para el acceso público?**
No se sabía si el proveedor lo permitía, y la IP de casa cambia. La entrada pública es AWS (IP fija) y el tráfico llega a
casa por la VPN, que la laptop inicia hacia afuera (no requiere abrir nada).

---

## D. VPN (donde se juntan Terraform, AWS, IP y CA)

**¿Qué configuración de OpenVPN usa?** (`ansible/templates/vpn/server.conf.j2`)
`proto tcp`, `dev tap`, `tls-crypt`, `tls-version-min 1.2`, cifrado de datos `AES-256-GCM`, `dh none` (usa curvas
elípticas), `topology subnet` y certificados de nuestra CA. Se ejecuta como `nobody` (sin privilegios) tras arrancar.

**¿TAP o TUN?**
TAP = capa 2 (un cable Ethernet virtual); TUN = capa 3 (solo paquetes IP). Los móviles solo soportan TUN. Por eso:
**laptop con TAP en el 1194** (extra) y **teléfono con TUN en el 1195**; el profesor confirmó que TUN vale.

**¿Por qué TCP y no UDP?**
Lo pide el enunciado. UDP suele ser más rápido; TCP se usa si el firewall bloquea UDP.

**¿Qué es `tls-crypt`?**
Una clave compartida que cifra también el canal de control. El servidor **ignora a quien no la tenga**, así que los
escaneos y ataques al handshake no llegan ni a la parte de certificados.

**¿Cómo se autentican cliente y servidor?**
**Mutuamente con certificados** de nuestra CA. El cliente verifica que el servidor tenga el uso `serverAuth`
(`remote-cert-tls server`); el servidor verifica el certificado del cliente (`clientAuth`).

**¿Dónde está la llave privada de la CA durante el despliegue?**
Solo en la laptop (`ca/private/ca.key`). A AWS solo viaja el certificado público de la CA y el certificado y llave **del
propio servidor**. Por eso Ansible emite los certificados en `localhost`.

---

## E. La CA propia (OpenSSL)

**¿Qué es una CA y qué es un certificado?**
Una **CA** es una entidad en la que los clientes confían y que **firma** certificados. Un **certificado** liga una llave
pública a un nombre (o IP) y lleva la firma de la CA. Si el navegador confía en la CA, confía en todo lo que ella firme.

**¿Por qué una CA propia y no Let's Encrypt para todo?**
Let's Encrypt solo da certificados para **dominios públicos** y necesita validar por Internet. Los nombres `.lan` y las IPs
privadas no se pueden validar, así que servicios internos y VPN usan nuestra CA. El sitio **público**
(`passnet-diego.duckdns.org`) sí usa Let's Encrypt, porque cualquier navegador lo acepta sin instalar nada.

**¿Cómo se crea? ¿Qué parámetros tiene?** (`ca/setup-ca.sh`)
- Llave **RSA 4096** y certificado raíz autofirmado, válido **10 años** (hasta 2036).
- `CN = PaaS.net Root CA`, `O = PaaS.net`.
- `basicConstraints = CA:true, pathlen:0` y `keyUsage = keyCertSign, cRLSign`: solo sirve para firmar, y **no puede crear CAs intermedias**.

**¿Cómo se emite un certificado de servidor?** (`ca/issue-cert.sh`)
1. El servidor genera su **llave privada** (RSA 2048).
2. Crea una **CSR** (solicitud de firma) con su llave pública y su nombre.
3. La CA firma la CSR con `openssl ca` y la registra en `db/index.txt`.
4. Se arma la **cadena completa** (certificado + CA) para nginx/Apache.
5. Se verifica con `openssl verify -CAfile ca.crt`.

**¿Qué es el SAN y por qué importa?**
*Subject Alternative Name*: la lista de nombres e IPs para los que vale el certificado. Los navegadores modernos **ignoran
el CN** y solo miran el SAN. Si entras por un nombre que no está en el SAN, avisa aunque confíe en la CA. Ejemplo real:
`wordpress.paasnet.lan` lleva `DNS:wordpress.paasnet.lan, DNS:web.paasnet.lan, IP:10.10.10.12`.

**¿Qué diferencia hay entre un certificado de servidor y uno de cliente?**
Servidor (`v3_server`): `extendedKeyUsage = serverAuth` y SAN obligatorio. Cliente (`v3_client`): `clientAuth`, sin SAN;
se identifica por el CN (`laptop`, `phone`). Así un cliente no puede hacerse pasar por servidor.

**¿Cuánto duran los certificados?**
Los de servidor y cliente, **825 días** (hasta febrero de 2029), el máximo que aceptan los navegadores para CAs privadas. La CA, 10 años.

**¿Qué pasa si alguien roba `ca.key`?**
Podría emitir certificados que nuestros clientes aceptarían. Por eso **no está en el repositorio** (`.gitignore` excluye
`*.key`). *Limitación honesta:* la llave está **sin contraseña** para poder automatizar; en producción llevaría contraseña
(`-aes256`) y viviría offline.

**¿Pueden revocar un certificado (por ejemplo, si se pierde el teléfono)?**
No hay lista de revocación (CRL) configurada. Es una limitación: habría que generar una CRL y agregar `crl-verify` a
OpenVPN. Una alternativa rápida sería emitir un certificado nuevo y dejar de aceptar el viejo.

**¿Cómo confían los clientes en la CA?**
Instalando `ca/ca.crt` (es **público**): en Ubuntu con `update-ca-certificates`, y en Firefox importándola en su propio
almacén de autoridades, porque no usa el del sistema.

**¿Por qué el candado sale verde en `wordpress.paasnet.lan` y no en un sitio cualquiera?**
Porque el navegador valida la **cadena**: el certificado de `wordpress.paasnet.lan` está firmado por *PaaS.net Root CA*, que
está en su lista de confianza, y el nombre coincide con el SAN.

---

## F. Comandos para demostrarlo (con el repo en la raíz)

```bash
# --- Terraform ---
(cd terraform && terraform plan)                 # debe decir: No changes
(cd terraform && terraform state list)           # los 5 recursos (+ data)
(cd terraform && terraform output)               # IP pública y comando ssh
# --- AWS / IP ---
ssh $K ubuntu@98.94.149.10 'systemctl is-active openvpn-server@server openvpn-server@tun; cat /etc/openvpn/ccd/laptop'
ip -br addr show tap0                            # 10.9.0.10/24
curl -s https://ifconfig.me                      # 98.94.149.10
# --- CA ---
openssl x509 -in ca/ca.crt -noout -subject -dates -ext basicConstraints,keyUsage
openssl verify -CAfile ca/ca.crt ca/issued/wordpress.paasnet.lan.crt          # OK
openssl x509 -in ca/issued/wordpress.paasnet.lan.crt -noout -ext subjectAltName,extendedKeyUsage
echo | openssl s_client -connect wordpress.paasnet.lan:443 -servername wordpress.paasnet.lan 2>/dev/null | openssl x509 -noout -issuer
echo | openssl s_client -connect passnet-diego.duckdns.org:443 -servername passnet-diego.duckdns.org 2>/dev/null | openssl x509 -noout -issuer   # Let's Encrypt
```

---

## G. Puntos débiles: dígalos usted antes de que los pregunten

| Debilidad | Cómo decirlo |
|---|---|
| SSH abierto a 0.0.0.0/0 | «Solo entra con llave, sin contraseña; lo ideal es limitar `admin_cidr` a nuestra IP.» |
| Estado de Terraform local | «Está solo en la laptop; en equipo se guardaría en S3 con bloqueo.» |
| `ca.key` sin contraseña | «Para automatizar el laboratorio; en producción con contraseña y fuera de línea.» |
| Sin revocación de certificados | «No hay CRL; es una mejora pendiente.» |
| Acceso público depende de la laptop | «Necesita la laptop encendida, con VPN y puente; el profesor aprobó el diseño.» |
| Un solo servidor VPN sin redundancia | «Una sola instancia; es un laboratorio, no producción.» |

**Regla general:** primero *qué problema resuelve*, luego *cómo lo hicimos aquí*, y por último *cómo lo probamos*.
