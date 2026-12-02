# Guía de estudio: qué hace cada servicio y cómo explicarlo

Para tú y tu compañero. Cada servicio sigue el mismo esquema: **qué es**, **cómo funciona aquí**, **por qué se hizo así**,
**qué decir en la defensa** (una o dos frases) y **cómo se prueba**. Los datos (IPs, puertos, nombres) están
verificados contra los archivos del proyecto. Este archivo es de estudio; no forma parte del PDF.

---

## 0. La idea general (léanla primero)

Un **servicio** es un programa que se queda escuchando en una dirección y un puerto, esperando que un **cliente** le
pida algo. Para que eso funcione, casi siempre intervienen las mismas piezas:

| Pieza | Problema que resuelve | Dónde está aquí |
|---|---|---|
| **DNS** | Usar nombres (`git.paasnet.lan`) en vez de IPs | BIND (172.30.0.53) y `/etc/hosts` |
| **Certificado TLS** | Cifrar el tráfico y probar que el servidor es quien dice ser | CA propia (OpenSSL) y Let's Encrypt |
| **Proxy inverso** | Una sola puerta HTTPS hacia varios servicios | nginx (`www`) y nginx en AWS |
| **Almacenamiento persistente** | Que los datos sobrevivan si el contenedor se borra | Volúmenes de Docker y discos de Kubernetes |
| **Automatización (IaC)** | Instalar siempre igual, sin hacer nada «a mano» | Terraform, Ansible, Compose, manifiestos de Kubernetes |

**Cuatro formas de ejecutar un servicio**, y por qué las usamos todas (es lo que pide el examen):

| Forma | Qué es | Ejemplo aquí |
|---|---|---|
| **Máquina virtual** | Un computador completo simulado, con su propio sistema operativo | `db` y `web` (rubro 1) |
| **Contenedor** | Un proceso aislado que comparte el kernel del anfitrión; liviano | Los 7 servicios de Compose (rubro 5) |
| **Pod en Kubernetes** | Un contenedor que un orquestador vigila y recrea solo | WordPress y MariaDB (rubro 3) |
| **Servidor en la nube** | Una máquina de AWS con IP fija | OpenVPN y nginx públicos (rubros 2 y 4) |

**La CA propia, en una frase:** una entidad certificadora que creamos nosotros con OpenSSL y que firma los certificados
de los servicios internos. Si el navegador confía en la CA, confía en todos sus certificados. Por eso importamos
`ca/ca.crt` una sola vez.

---

## Rubro 1: base de datos, web y CMS sin contenedores (20 %)

**Qué es:** un **CMS** (WordPress) es un programa para crear y administrar un sitio sin programarlo. Tiene un panel,
una aplicación (PHP) y una **base de datos** donde guarda entradas y usuarios. Aquí la aplicación y la base viven en
**máquinas distintas**, que es lo que exige el enunciado.

```
Navegador ──HTTPS──► VM web (Apache + PHP + WordPress, 10.10.10.12) ──SQL──► VM db (MySQL, 10.10.10.11)
```

**Cómo funciona aquí**
- Dos VMs KVM creadas con un script (imagen Ubuntu «cloud» y cloud-init) y configuradas con **Ansible**.
- MySQL escucha en la red privada y el usuario `wp` **solo puede conectarse desde la IP de `web`**; `root` solo entra local.
- Apache sirve WordPress con HTTPS usando un certificado firmado por nuestra CA.
- Ansible es **idempotente**: una segunda corrida da `changed=0`.

**Por qué así:** separar la base de la aplicación es una buena práctica de seguridad (la base no es alcanzable desde fuera)
y de escalado. Sin contenedores, porque el rubro lo pide así.

**Decir en la defensa:** *«WordPress corre en una VM y guarda todo en MySQL, que está en otra VM; el usuario de la base solo
acepta conexiones desde la IP del servidor web. Todo se instaló con Ansible».*

**Prueba:** publicar una entrada y verla con `SELECT` en la VM `db` (pasos 1.7 de la guía de defensa).

**Anécdota útil:** WordPress se actualizó solo de la 6.8 a la 7.1.5 y dejó el panel pidiendo migrar la base. Lo
resolvimos migrando y desactivando las actualizaciones automáticas (`AUTOMATIC_UPDATER_DISABLED`).

---

## Rubro 2: VPN con infraestructura como código (20 %)

**Qué es:** una **VPN** crea un túnel cifrado entre dos puntos sobre Internet, como si estuvieran en la misma red.
**Infraestructura como código (IaC)** significa describir lo que se necesita en archivos, y que una herramienta lo cree.

```
Laptop (tap0 10.9.0.10) ═══túnel TAP 1194/tcp═══► servidor AWS (10.9.0.1) ──NAT──► Internet
Teléfono (tun, 10.9.1.2) ═══túnel TUN 1195/tcp═══► servidor AWS (10.9.1.1) ──NAT──► Internet
```

**Cómo funciona aquí**
- **Terraform** crea en AWS la instancia (t3.micro), la IP elástica (98.94.149.10), el grupo de seguridad y la llave SSH.
  Responde a «**qué existe**».
- **Ansible** instala OpenVPN y genera los perfiles `.ovpn`. Responde a «**cómo está configurado**».
- **Dos servidores OpenVPN**, ambos por TCP: **TAP** (1194, la laptop) y **TUN** (1195, el teléfono). El profesor
  confirmó que TUN vale y que TAP cuenta como extra.
- Autenticación por **certificados** de nuestra CA, canal de control cifrado con `tls-crypt` y cifrado de datos AES-256-GCM.
- El **NAT** hace que los clientes salgan a Internet con la IP de AWS (por eso `ifconfig.me` muestra 98.94.149.10).

**TAP vs TUN en una frase:** TAP trabaja en capa 2 (como un cable Ethernet virtual); TUN en capa 3 (solo paquetes IP). Los
celulares solo soportan TUN.

**Decir en la defensa:** *«Terraform crea el servidor en AWS y Ansible lo configura; la laptop se conecta con TAP y el
teléfono con TUN, ambos con certificados de nuestra CA. Se ve que el tráfico sale por AWS porque la IP pública cambia».*

**Prueba:** `terraform plan` → *No changes*; `ip -br addr show tap0`; `curl https://ifconfig.me`; el teléfono muestra la misma IP.

**Anécdota útil:** Terraform quiso recrear el servidor porque Canonical publicó una imagen nueva; lo evitamos con
`ignore_changes` sobre la AMI.

---

## Rubro 3: CMS con Kubernetes (10 %)

**Qué es:** **Kubernetes** es un orquestador: tú describes el estado deseado («quiero 1 WordPress y 1 base de datos») y él
lo mantiene, recreando lo que falle. **k3s** es una versión liviana, certificada, de un solo nodo.

```
Navegador ──HTTPS──► Ingress (Traefik) ──► Service wordpress ──► Pod WordPress ──► Pod MariaDB
                                                                       │                │
                                                                  disco 1 GB       disco 1 GB
```

**Cómo funciona aquí**
- **MariaDB** es un **StatefulSet** (un pod con identidad estable, para datos) y **WordPress** un **Deployment**.
- Cada uno con un **PersistentVolumeClaim** de 1 GB: los datos sobreviven si el pod muere.
- **Secrets** guardan las contraseñas y el certificado TLS; no están en el repositorio.
- El **Ingress** (Traefik) recibe `cms.paasnet.lan` por HTTPS y lo manda al servicio correcto; HTTP redirige a HTTPS.
- **Autorrecuperación:** si borras el pod, Kubernetes lo recrea en ~20 s y el sitio vuelve con su contenido.

**Por qué así:** es la forma estándar de ejecutar aplicaciones con estado en un clúster. Un solo nodo y una réplica
significa que **no hay alta disponibilidad**; es una limitación documentada.

**Decir en la defensa:** *«WordPress y MariaDB corren como pods con discos persistentes; el Ingress les pone HTTPS. Si borro el
pod, Kubernetes lo recrea solo y los datos siguen porque están en el volumen».*

**Prueba:** borrar el pod de WordPress (paso 3.4) y ver la entrada en MariaDB (paso 3.6).

---

## Rubro 4: acceso público con dominio (10 %)

**Qué es:** hacer que el CMS sea alcanzable desde Internet con un nombre. Un servicio de **DNS dinámico** (DuckDNS) asocia
el nombre a una IP, y **Let's Encrypt** da certificados públicos gratis que cualquier navegador acepta.

```
Visitante ──► passnet-diego.duckdns.org (→ 98.94.149.10)
          ──HTTPS──► nginx en AWS (certificado de Let's Encrypt)
          ──por la VPN──► laptop 10.9.0.10:8443 (puente en Python)
          ──► CMS en Kubernetes (10.10.10.13:443)
```

**Cómo funciona aquí**
- **No se abren puertos en tu casa** (no sabíamos si el proveedor lo permite): la entrada pública es el servidor de AWS,
  que ya tiene IP fija.
- **nginx** en AWS termina HTTPS. **certbot** pide y renueva solo el certificado (`certbot.timer`).
- nginx reenvía por la **VPN** hasta la laptop; el **puente `cms_forward.py`** (Python, solo biblioteca estándar) copia
  los bytes hasta el CMS. El salto interno también va cifrado y nginx lo valida con nuestra CA.
- WordPress arma sus URLs con el nombre público, **solo si está en una lista de permitidos** (evita que un encabezado
  falso cambie las direcciones).

**Limitación honesta:** funciona solo mientras la laptop esté encendida, con la VPN conectada y el puente activo; si no,
nginx muestra «CMS no disponible». El profesor aprobó este diseño (DuckDNS + Let's Encrypt).

**Decir en la defensa:** *«El dominio apunta al servidor de AWS, que termina HTTPS con un certificado real y reenvía el
tráfico por la VPN hasta el CMS en Kubernetes. Así no abrimos puertos en la casa».*

**Prueba:** `dig` desde 8.8.8.8, ver el emisor del certificado, abrir el sitio desde el teléfono y ver la visita en el
registro de nginx (pasos 4.1 a 4.4).

---

## Rubro 5: servicios con Docker Compose (30 %)

**Qué es:** **Docker** ejecuta procesos aislados (contenedores) a partir de imágenes. **Compose** describe varios
contenedores en un archivo y los levanta juntos. Todos viven en una red propia (172.30.0.0/24) con **IP fija** por servicio.

### Servidor web con HTTPS (`www`, nginx, 172.30.0.10)

- **Qué es:** un servidor web que entrega páginas. nginx también hace de **proxy inverso**.
- **Aquí:** puerto 80 redirige a 443; TLS 1.2 y 1.3 con un certificado de nuestra CA. Atiende `www.paasnet.lan` (página
  estática), `cloud.paasnet.lan` (proxy hacia ownCloud) y `git.paasnet.lan` (proxy hacia Gitea).
- **Idea clave:** nginx mira el **nombre** con que lo llamaron y decide a qué servicio mandar la petición.
- **Decir:** *«Un solo nginx con HTTPS atiende varios nombres y reenvía a cada servicio por dentro».*
- **Prueba:** `./scripts/check_services.py www`.

### DNS (`dns`, BIND, 172.30.0.53)

- **Qué es:** traduce nombres a IPs (y al revés). BIND es el servidor de DNS más usado.
- **Aquí:** zona `paasnet.lan` (registros A, MX, NS) y zona inversa; **recursión solo para nuestras redes**
  (172.30.0.0/24, 10.10.10.0/24, 10.9.0.0/24, localhost), con reenvío a 1.1.1.1 y 9.9.9.9.
- **Idea clave:** un DNS con recursión abierta a todo Internet se puede usar para ataques; por eso la limitamos.
- **Decir:** *«BIND es autoritativo para paasnet.lan y resuelve lo demás por reenvío, pero solo para redes nuestras».*
- **Prueba:** `dig +short @172.30.0.53 www.paasnet.lan` y `./scripts/check_services.py dns`.

### DHCP (`dhcp`, ISC dhcpd, 172.30.0.67)

- **Qué es:** reparte configuración de red (IP, puerta de enlace, DNS) automáticamente a quien se conecta.
- **Aquí:** entrega IPs del rango **172.30.0.100 a 172.30.0.150**, con puerta de enlace 172.30.0.1, nuestro BIND como DNS y
  el dominio `paasnet.lan`. Los servicios tienen IP fija **fuera** de ese rango.
- **Idea clave:** el cliente no tiene IP todavía, así que pide por **difusión** (broadcast); por eso el contenedor necesita
  permisos de red especiales.
- **Limitación:** se demostró dentro de la red de Docker, no en la red de la casa.
- **Decir:** *«Un cliente recién conectado pide por broadcast y dhcpd le da IP, puerta de enlace y nuestro DNS».*
- **Prueba:** `./scripts/check_services.py dhcp`.

### ownCloud (`owncloud`, 172.30.0.20, con MariaDB y Redis)

- **Qué es:** una nube de archivos propia, parecida a Google Drive.
- **Aquí:** ownCloud 10.15 con **MariaDB** (datos) y **Redis** (caché); queda detrás del proxy HTTPS de nginx. El
  administrador y las claves vienen de `compose/.env`, que no está en el repositorio.
- **Idea clave:** tres contenedores que cooperan; ownCloud espera a que la base y Redis estén «sanos» antes de arrancar.
- **Decir:** *«ownCloud guarda los archivos en un volumen y su información en MariaDB; se accede por HTTPS a través de nginx».*
- **Prueba:** iniciar sesión como `admin`, subir un archivo, y `./scripts/check_services.py owncloud` (clave buena = 200, mala = 401).

### Correo (`mail`, Postfix + Dovecot, 172.30.0.25)

- **Qué es:** **Postfix** envía y recibe correo entre servidores (SMTP); **Dovecot** deja que cada usuario lea su buzón (IMAP).
- **Aquí:** docker-mailserver para el dominio `paasnet.lan`; cuentas `admin`, `ana` y `beto`; TLS con certificado de nuestra
  CA; SMTP en 25/587/465 e IMAP en 143/993. Sin antivirus ni antispam (son pesados y no hacen falta).
- **Idea clave:** el registro **MX** del DNS le dice a los demás servidores a quién entregar el correo del dominio.
- **Decir:** *«ana envía por el puerto 587 con STARTTLS y login, Postfix lo entrega en el buzón de beto, y beto lo lee por IMAPS».*
- **Prueba:** `./scripts/check_services.py mail`.

### Schleuder (`schleuder`, 172.30.0.26)

- **Qué es:** una **lista de correo cifrada**. Los suscriptores mandan un correo cifrado a la lista y Schleuder lo
  descifra, lo **vuelve a cifrar para cada suscriptor** con su llave GPG y lo reenvía.
- **Aquí:** lista `dev@lists.paasnet.lan`; el servidor de correo envía todo lo de `lists.paasnet.lan` a Schleuder
  (`transport`); la lista tiene `receive_encrypted_only true`, o sea **rechaza el texto plano**.
- **Idea clave:** los suscriptores no necesitan conocerse las llaves entre sí, solo la de la lista. Cuenta como servicio
  aparte del correo (lo confirmó el profesor).
- **Decir:** *«Si ana manda un mensaje sin cifrar a la lista, se rechaza; si lo manda cifrado, beto lo recibe re-cifrado para
  él y lo descifra con su llave».*
- **Prueba:** `./scripts/check_services.py schleuder`.

### Servidor Git, extra (`git`, Gitea, 172.30.0.30)

- **Qué es:** guarda repositorios de código con su historial; es como tener tu propio GitHub.
- **Aquí:** Gitea con SQLite, sin SSH ni registro público, publicado por el nginx de `www` como `git.paasnet.lan`, con
  certificado propio de la CA. Usuario administrador `paasadmin`.
- **Idea clave:** el servicio se separa en capas: nombre (DNS), cifrado (TLS en nginx), aplicación (Gitea) y datos (volumen).
- **Decir:** *«Gitea corre en un contenedor, nginx le pone HTTPS y el DNS le da nombre; cualquier cliente lo usa como un
  servidor Git normal».*
- **Prueba:** `./scripts/check_services.py git` (hace un `git push` y un `git clone` y compara el contenido).

---

## Rubro 6: documentación (10 %)

Qué debe quedar claro: **qué se hizo, cómo se instala, cómo se probó y qué falta**. El PDF se genera desde los `.md`
con `uv run --with markdown docs/build.py` y su reporte de commits se arma solo desde `git log`.

---

## Preguntas que podrían hacerles (y por dónde responder)

| Pregunta | Idea para responder |
|---|---|
| ¿Por qué la base de datos está en otra máquina? | Seguridad (no es alcanzable desde fuera) y lo exige el enunciado |
| ¿Qué es un certificado y quién lo firma? | Prueba la identidad del servidor; lo firma nuestra CA (o Let's Encrypt en el sitio público) |
| ¿Qué diferencia hay entre VM y contenedor? | La VM simula un computador completo; el contenedor es un proceso aislado y liviano |
| ¿Qué pasa si se cae un pod? | Kubernetes lo recrea solo; los datos sobreviven en el volumen persistente |
| ¿Qué es la infraestructura como código? | Describir la infraestructura en archivos, para que sea reproducible y revisable |
| ¿Por qué TAP en la laptop y TUN en el teléfono? | Los móviles solo soportan TUN; el profesor aceptó TUN y cuenta TAP como extra |
| ¿Qué pasa si apago la laptop? | El acceso público depende de ella (VPN y puente); se documenta como limitación |
| ¿Qué falta o qué no hicieron? | FileServer, LDAP/AD, LTSP, OpenStack y BigBlueButton; no puntúan en la rúbrica y habrían exigido más VMs |
| ¿Cómo comprueban que todo funciona? | `scripts/check_services.py` hace pruebas reales de punta a punta (7 servicios) |

**Regla para cualquier pregunta:** primero *qué problema resuelve* esa pieza, luego *cómo lo hicimos aquí*, y por último
*cómo lo probamos*.
