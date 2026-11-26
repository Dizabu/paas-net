# Entidad certificadora (CA) propia de PaaS.net

Todo el procedimiento con OpenSSL. Los scripts hacen exactamente lo que se explica aquí.

## Qué es y por qué

El servidor web HTTPS necesita un certificado. En vez de usar uno comprado o de
Let's Encrypt, montamos nuestra propia CA: una llave y un certificado raíz que
firman los certificados de nuestros servidores. Un navegador confía en el
servidor solo si confía en la CA que lo firmó, así que **instalamos `ca.crt` en
los clientes**.

## Archivos

| Archivo | Qué es | ¿Va al repo? |
|---|---|---|
| `openssl-ca.cnf` | Configuración de OpenSSL (políticas y extensiones) | sí |
| `setup-ca.sh` | Crea la CA (una vez) | sí |
| `issue-cert.sh` | Emite un certificado de servidor | sí |
| `ca.crt` | Certificado raíz, **público** | sí |
| `private/ca.key` | Llave privada de la CA, **secreta** | **no** |
| `issued/*.key` | Llaves privadas de los servidores | **no** |
| `issued/*.crt`, `*.fullchain.crt` | Certificados emitidos | sí |
| `db/` | Registro interno de `openssl ca` (índice y serial) | no |

## Paso 1. Crear la CA

```bash
./setup-ca.sh
```

Equivale a:

```bash
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -out private/ca.key
openssl req -config openssl-ca.cnf -new -x509 -sha256 -days 3650 \
  -key private/ca.key -extensions v3_ca \
  -subj "/O=PaaS.net/CN=PaaS.net Root CA" -out ca.crt
```

El certificado raíz queda con `CA:TRUE` y `keyUsage = keyCertSign, cRLSign`:
solo sirve para firmar otros certificados.

## Paso 2. Emitir el certificado del servidor

```bash
./issue-cert.sh wordpress.paasnet.lan \
  "DNS:wordpress.paasnet.lan,DNS:web.paasnet.lan,IP:10.10.10.12"
```

Equivale a:

```bash
# 1. el servidor genera su llave privada
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out issued/<nombre>.key
# 2. y una solicitud de firma (CSR) con su llave publica
openssl req -config openssl-ca.cnf -new -key issued/<nombre>.key \
  -subj "/O=PaaS.net/CN=<nombre>" -out issued/<nombre>.csr
# 3. la CA firma la CSR (SAN llega por variable de entorno)
SAN="DNS:...,IP:..." openssl ca -batch -config openssl-ca.cnf \
  -extensions v3_server -notext -in issued/<nombre>.csr -out issued/<nombre>.crt
```

El **SAN** (Subject Alternative Name) es lo que el navegador compara con la
dirección que escribió el usuario; el CN ya no se usa. Si se entra por un nombre
o IP que no está en el SAN, el navegador avisa aunque confíe en la CA.

## Paso 3. Verificar

```bash
openssl verify -CAfile ca.crt issued/wordpress.paasnet.lan.crt   # debe decir: OK
openssl x509 -in issued/wordpress.paasnet.lan.crt -noout -text   # revisar SAN y fechas
```

## Paso 4. Confiar en la CA en los clientes

Ubuntu (curl, apt, etc.):

```bash
sudo cp ca.crt /usr/local/share/ca-certificates/paasnet-ca.crt
sudo update-ca-certificates
```

Firefox usa su propio almacén: *Ajustes → Privacidad y seguridad → Certificados →
Ver certificados → Autoridades → Importar* `ca.crt`, marcando "Confiar para
identificar sitios web". Chrome/Chromium usan el almacén del sistema.

Para entrar por nombre hasta que BIND lo resuelva, en el cliente:

```bash
echo "10.10.10.12 wordpress.paasnet.lan" | sudo tee -a /etc/hosts
```

## Notas de seguridad

- `private/ca.key` está sin contraseña para poder automatizar el laboratorio. En
  producción llevaría contraseña (`-aes256`) y viviría offline. Quien la tenga
  puede emitir certificados que los clientes aceptarán: no debe subirse al repo.
- `pathlen:0` en la raíz: no se pueden crear CAs intermedias debajo de ella.
- Los certificados de servidor duran 825 días, el máximo que aceptan los
  navegadores actuales para certificados de CAs privadas.
