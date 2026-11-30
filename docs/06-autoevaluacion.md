# 6. Autoevaluación

## 6.1 Estado final del trabajo

| Rubro | Estado | Evidencia |
|---|---|---|
| BD, servidor web y CMS sin contenedores | Funciona. WordPress responde por HTTPS usando la base de datos de otra VM. **Falta completar el instalador de WordPress en el navegador.** | Sitio instalado y respondiendo por HTTPS con la CA propia; TLS 1.0 y 1.1 rechazados, 1.2 y 1.3 aceptados; la VM `web` ve la base remota; el usuario `wp` solo entra desde la IP de `web` y `root` no entra por la red |
| VPN con IaC | Funciona desde la laptop (TCP + TAP, que el profesor cuenta como extra). Segundo servidor TUN (1195/tcp) y perfil `phone.ovpn`; **verificado con un teléfono real**: el celular mostró la IP de AWS (98.94.149.10) y el registro de OpenVPN muestra al cliente `phone` autenticado con su certificado, con IP 10.9.1.2, AES-256-GCM y tráfico enrutado por el NAT. | `curl https://ifconfig.me` devolvió la IP de AWS con la VPN activa; segunda ejecución de Ansible con `changed=0` |
| CMS con Kubernetes | Funciona: WordPress + MariaDB con discos persistentes e Ingress HTTPS. | Los pods se recrearon solos tras borrarlos y el sitio volvió a responder en unos 25 segundos |
| Acceso público con dominio | Funciona: `https://passnet-diego.duckdns.org` con certificado de Let's Encrypt. **Depende de que la laptop esté conectada a la VPN.** | Certificado válido sin pasar la CA propia; el puerto 80 redirige; con el puente apagado se muestra un aviso claro; simulacro de renovación exitoso; **verificado desde un iPhone** (Safari, HTTP/2, desde la IP pública de la casa y sin la VPN): el registro de nginx en AWS muestra la página y sus recursos con respuesta 200 |
| 6 servicios con Docker Compose | Funcionan los seis, más el servidor Git como extra. | `scripts/check_services.py` → 7/7 correctos (6 del rubro + Git extra) |
| Documentación | Este documento. | — |

**Prueba de reconstrucción desde cero.** Para comprobar que el repositorio reproduce el despliegue de Kubernetes sin depender del estado previo, se creó una VM nueva (`k8s-test`, imagen virgen de Ubuntu, sin k3s) y se ejecutó `ansible-playbook k8s.yml` contra ella: terminó con `failed=0` en 1 min 10 s, el CMS respondió con certificado válido de la CA propia y una segunda corrida dio `changed=0`. La VM de prueba se eliminó después sin tocar las VMs reales.

## 6.2 Problemas encontrados

| Problema | Causa | Solución |
|---|---|---|
| No existía `/dev/kvm` | El módulo `kvm_amd` no estaba cargado | `modprobe kvm_amd` y se dejó persistente |
| MySQL no aceptaba conexiones de la red (WordPress daba error 500) | `mysqld.cnf` de Ubuntu fija `127.0.0.1` y se lee después de un archivo llamado `99-paas.cnf` | Se renombró a `zz-paas.cnf` para que se lea al final |
| `openssl req` fallaba al crear la CA | OpenSSL expande todo el `.cnf` y la variable `SAN` no existía | Se exporta un valor de relleno en `setup-ca.sh` |
| Terraform rechazó el grupo de seguridad | AWS no permite el apóstrofo en la descripción de una regla | Se quitó el apóstrofo |
| `schleuder-cli` no conectaba con su API | Espera la huella del certificado en hexadecimal, **minúsculas y sin dos puntos** | Se corrigió la huella en el arranque del contenedor (hallado leyendo el código de la herramienta) |
| El servidor de correo no aplicaba `postfix-main.cf` | docker-mailserver solo lo aplica al **crear** el contenedor | `docker compose up -d --force-recreate mail` |
| La lista de Schleuder aceptaba texto plano | Por defecto solo cifra lo que **sale**, no rechaza lo que entra | `receive_encrypted_only true` |
| Falló el Ingress de Kubernetes | k3s instala los CRDs de Traefik de forma asíncrona | El playbook espera con reintentos a que existan |
| nginx no cargaba la configuración en AWS | La directiva `http2 on;` existe desde nginx 1.25.1; el servidor tiene la 1.24 | `listen 443 ssl http2;` |
| **El disco se llenó y las VMs se pausaron** | Los discos qcow2 solo crecen: sin `discard`, `web` llegó a 6 GB y `db` a 7 GB aunque por dentro usaban unos 2.5 GB | Se liberaron cachés regenerables y una imagen de Docker sin uso; se activó `discard` y `fstrim` (las VMs bajaron a 1.2 y 1.5 GB) |
| El panel `/wp-admin` de la VM `web` redirigía a `upgrade.php` en bucle aparente | El actualizador automático de WordPress subió el código de 6.8 a 7.1.5 y la base de datos quedó en el formato anterior (pedía «Database Update Required») | Se completó la migración desde el navegador y se agregó `AUTOMATIC_UPDATER_DISABLED` a la plantilla de `wp-config.php`, para que la versión la fije solo Ansible. Lo mismo se aplicó de forma preventiva al WordPress de Kubernetes (`k8s/20-wordpress.yaml`), cuyo código también vive en un disco persistente |
| Tras reiniciar la laptop las VMs no arrancaron (`/dev/kvm` no existía) | La lista negra de `modprobe` del equipo (`blacklist-kvm.conf`) impide cargar `kvm_amd` en el arranque, aunque esté en `modules-load.d` | Servicio `paasnet-kvm.service` que carga el módulo con `modprobe` antes de libvirt; se descubrió en la prueba de reinicio |
| El playbook de Kubernetes no era idempotente (`changed=5` en la segunda corrida) | Subía y borraba la llave TLS en cada corrida, y `kubectl apply` informa siempre «configured» para el StatefulSet de MariaDB (artefacto de `volumeClaimTemplates`) | El Secret TLS solo se instala si no existe y el cambio se detecta leyendo la salida de `kubectl`; ahora `changed=0` (se encontró en la auditoría final) |
| El token de DuckDNS quedó visible en una captura de pantalla | Error de manejo de credenciales | Se recomendó regenerarlo; el token no se usó |

## 6.3 Limitaciones

- **Servicios no implementados:** Windows Domain Controller (Active Directory), Linux Domain Controller (LDAP),
  FileServer en FreeBSD con jails (FTP, SMB y NFS), LTSP, OpenStack y BigBlueButton. El único servicio extra implementado es el servidor Git (Gitea).
- **Teléfono:** el profesor confirmó que TUN es válido (y que TAP es extra). Se agregó un servidor TUN y se probó con un
  teléfono real (app OpenVPN Connect, sin root). El perfil `phone.ovpn` lleva la llave privada y solo se pasa por un medio controlado.
- **DHCP:** se demostró dentro de la red de Docker (un cliente de prueba obtiene IP). No se publicó para la red de la casa.
- **Acceso público dependiente de la laptop:** el tráfico llega al CMS por la VPN y un puente que corre en la laptop.
- **Kubernetes sin alta disponibilidad:** un solo nodo y una réplica de WordPress (su disco es de un solo escritor).
- **Seguridad de laboratorio:** la llave de la CA no tiene contraseña; SSH al servidor de AWS está abierto a cualquier
  origen (solo entra quien tenga la llave); Let's Encrypt se registró sin correo; las cuentas de correo de
  demostración comparten contraseña.
- **DuckDNS:** el registro se creó estando conectado a la VPN, por lo que apunta a la IP de AWS; la
  actualización automática con el token no se usó.
- **Disco del anfitrión:** el espacio fue limitado durante todo el proyecto; hay que vigilar `df -h /`.

## 6.4 Reporte de commits de git

{{COMMITS}}

## 6.5 Autoevaluación con la rúbrica

Notas **propuestas** (de 0 a 10) a partir de la evidencia de §6.1. Son un borrador: cada estudiante debe
ajustarlas según su criterio.

| Rubro | Peso | Nota propuesta | Justificación |
|---|---:|---:|---|
| Base de datos, servidor web y CMS sin contenedores | 20 % | 9 | Todo funciona con HTTPS; sube a 10 al completar el instalador de WordPress |
| VPN con IaC | 20 % | 9 | Terraform + Ansible, TCP + TAP (extra) y TUN; probada en la laptop y en un teléfono real |
| CMS con Kubernetes | 10 % | 9 | StatefulSet, Deployment, Ingress, Secrets y recuperación automática; un solo nodo |
| Acceso público con dominio | 10 % | 8 | Certificado público válido y renovación; depende de la laptop; falta probar desde un teléfono con datos móviles |
| 6 servicios con Docker Compose | 30 % | 9 | Seis servicios verificados de punta a punta con un script; DHCP solo en la red de Docker |
| Documentación | 10 % | — | A definir por los estudiantes |

### Autoevaluación del aprendizaje

Escala: [1] Muy malo, [2] Malo, [3] Regular, [4] Bueno, [5] Muy bueno. *A completar por cada estudiante.*

| Rubro | [1] | [2] | [3] | [4] | [5] |
|---|:-:|:-:|:-:|:-:|:-:|
| Aprendizaje de servicios | ☐ | ☐ | ☐ | ☐ | ☐ |
| Aprendizaje de IaC | ☐ | ☐ | ☐ | ☐ | ☐ |
| Aprendizaje de PaaS | ☐ | ☐ | ☐ | ☐ | ☐ |
