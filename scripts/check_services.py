#!/usr/bin/env python3
"""Verifica de punta a punta los servicios de Docker Compose de PaaS.net.

Cada prueba hace lo que haria un cliente real y valida contra la CA propia
(ca/ca.crt); asi se comprueba tambien que los certificados sean correctos.

Uso:  ./scripts/check_services.py            # todos los servicios
      ./scripts/check_services.py dns mail   # solo algunos

Solo usa la biblioteca estandar de Python, mas `dig` y `docker` del sistema.
Sale con codigo 1 si alguna prueba falla (util para automatizar).
"""
from __future__ import annotations

import email.message
import imaplib
import json
import os
import smtplib
import socket
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid
from base64 import b64encode
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
CA = RAIZ / "ca" / "ca.crt"

# IPs fijas de docker-compose.yml
IP_DNS, IP_WWW, IP_MAIL, IP_DHCP = "172.30.0.53", "172.30.0.10", "172.30.0.25", "172.30.0.67"
LISTA = "dev@lists.paasnet.lan"  # lista de Schleuder creada por compose/schleuder/setup-demo.sh
GNUPG_DEMO = RAIZ / "compose" / "schleuder" / "demo-gnupg"  # llaves de ana y beto


def leer_env() -> dict[str, str]:
    """Lee compose/.env (contrasenas generadas por init.sh)."""
    env = {}
    for linea in (RAIZ / "compose" / ".env").read_text().splitlines():
        if "=" in linea and not linea.startswith("#"):
            clave, valor = linea.split("=", 1)
            env[clave] = valor
    return env


def contexto_tls() -> ssl.SSLContext:
    """Contexto que confia SOLO en nuestra CA (no en las del sistema)."""
    return ssl.create_default_context(cafile=str(CA))


def ejecutar(*cmd: str, timeout: int = 20) -> str:
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    return (r.stdout + r.stderr).strip()


# --------------------------------------------------------------------------- pruebas


def probar_dns() -> str:
    """BIND responde registros propios, MX, inversa y resuelve nombres externos."""
    def dig(*args: str) -> str:
        return ejecutar("dig", "+short", "+time=3", "+tries=1", f"@{IP_DNS}", *args)

    esperado = {"www.paasnet.lan": IP_WWW, "mail.paasnet.lan": IP_MAIL, "wordpress.paasnet.lan": "10.10.10.12"}
    for nombre, ip in esperado.items():
        obtenido = dig(nombre, "A")
        assert obtenido == ip, f"{nombre}: esperaba {ip}, obtuvo {obtenido!r}"
    assert "mail.paasnet.lan." in dig("paasnet.lan", "MX"), "falta el registro MX"
    assert dig("-x", IP_MAIL) == "mail.paasnet.lan.", "la zona inversa no responde"
    assert dig("example.com", "A"), "no resuelve nombres externos (recursion)"
    return "A, MX, PTR y recursion correctos"


def _https(nombre: str, ruta: str, ip: str, **kw) -> tuple[int, bytes]:
    """GET por HTTPS a `ip` verificando el certificado contra `nombre` y nuestra CA."""
    ctx = contexto_tls()
    sock = socket.create_connection((ip, 443), timeout=10)
    tls = ctx.wrap_socket(sock, server_hostname=nombre)  # falla si el cert no corresponde
    auth = kw.get("auth")
    cab = f"GET {ruta} HTTP/1.1\r\nHost: {nombre}\r\nConnection: close\r\n"
    if auth:
        cab += "Authorization: Basic " + b64encode(auth.encode()).decode() + "\r\n"
    tls.sendall((cab + "\r\n").encode())
    datos = b""
    while chunk := tls.recv(65536):
        datos += chunk
    tls.close()
    codigo = int(datos.split(b" ", 2)[1])
    return codigo, datos


def probar_www() -> str:
    """nginx sirve HTTPS con certificado valido de nuestra CA y redirige el puerto 80."""
    codigo, cuerpo = _https("www.paasnet.lan", "/", IP_WWW)
    assert codigo == 200 and b"PaaS.net" in cuerpo, f"HTTP {codigo}"
    # Con el contexto por defecto (sin nuestra CA) la conexion debe ser rechazada.
    try:
        ctx = ssl.create_default_context()
        ctx.load_default_certs()
        with socket.create_connection((IP_WWW, 443), timeout=10) as s:
            ctx.wrap_socket(s, server_hostname="www.paasnet.lan")
        sin_ca = "el sistema ya confia en la CA"
    except ssl.SSLCertVerificationError:
        sin_ca = "rechazado sin la CA"
    req = urllib.request.Request(f"http://{IP_WWW}/", headers={"Host": "www.paasnet.lan"})
    opener = urllib.request.build_opener(type("NoRedir", (urllib.request.HTTPRedirectHandler,),
                                              {"redirect_request": lambda *a, **k: None}))
    try:
        opener.open(req, timeout=10)
        raise AssertionError("el puerto 80 no redirige")
    except urllib.error.HTTPError as e:
        assert e.code == 301 and e.headers["Location"].startswith("https://"), f"HTTP {e.code}"
    return f"HTTP 200 con certificado valido; 80 redirige a HTTPS; {sin_ca}"


def probar_owncloud() -> str:
    """OwnCloud responde tras el reverse proxy y autentica al admin (WebDAV)."""
    env = leer_env()
    codigo, cuerpo = _https("cloud.paasnet.lan", "/status.php", IP_WWW)
    estado = json.loads(cuerpo.split(b"\r\n\r\n", 1)[1])
    assert estado["installed"], "OwnCloud no esta instalado"
    bien, _ = _https("cloud.paasnet.lan", "/remote.php/webdav/", IP_WWW,
                     auth=f"admin:{env['OWNCLOUD_ADMIN_PASSWORD']}")
    mal, _ = _https("cloud.paasnet.lan", "/remote.php/webdav/", IP_WWW, auth="admin:clave-mala")
    assert (bien, mal) == (200, 401) or (bien in (200, 207) and mal == 401), f"clave buena={bien}, mala={mal}"
    return f"OwnCloud {estado['versionstring']}; login correcto={bien}, clave mala={mal}"


def probar_dhcp() -> str:
    """Un cliente recien conectado a la red obtiene IP por broadcast."""
    salida = ejecutar("docker", "run", "--rm", "--network", "paasnet-compose", "alpine:latest",
                      "udhcpc", "-i", "eth0", "-n", "-q", "-f", "-s", "/bin/true", "-t", "3")
    linea = next((l for l in salida.splitlines() if "lease of" in l), None)
    assert linea and IP_DHCP in linea, f"sin concesion: {salida[-200:]}"
    return linea.replace("udhcpc: ", "")


def probar_mail() -> str:
    """ana envia por 587 (STARTTLS + login) y beto lo lee por IMAPS (993)."""
    env = leer_env()
    clave = env["MAIL_PASSWORD"]
    asunto = f"prueba-{uuid.uuid4().hex[:8]}"

    msg = email.message.EmailMessage()
    msg["From"], msg["To"], msg["Subject"] = "ana@paasnet.lan", "beto@paasnet.lan", asunto
    msg.set_content("Hola Beto, este correo viajo por Postfix y esta en Dovecot.")
    with smtplib.SMTP(IP_MAIL, 587, timeout=20) as smtp:
        smtp.starttls(context=contexto_tls())  # valida contra el SAN IP:172.30.0.25
        smtp.login("ana@paasnet.lan", clave)
        smtp.send_message(msg)

    for _ in range(15):  # la entrega local es casi inmediata
        with imaplib.IMAP4_SSL(IP_MAIL, 993, ssl_context=contexto_tls(), timeout=20) as imap:
            imap.login("beto@paasnet.lan", clave)
            imap.select("INBOX")
            _, ids = imap.search(None, "SUBJECT", f'"{asunto}"')
            if ids[0]:
                return f"ana -> beto entregado ({asunto}), TLS validado en SMTP e IMAP"
        time.sleep(1)
    raise AssertionError(f"el correo {asunto} no llego a la bandeja de beto")


def _gpg(*args: str, entrada: bytes | None = None) -> bytes:
    """Ejecuta gpg con el llavero de demostracion (nunca el del usuario)."""
    r = subprocess.run(["gpg", "--homedir", str(GNUPG_DEMO), "--batch", "--yes", "--quiet",
                        "--trust-model", "always", *args],
                       input=entrada, capture_output=True, timeout=30)
    assert r.returncode == 0, f"gpg {args[0]} fallo: {r.stderr.decode()[:200]}"
    return r.stdout


def _enviar_como_ana(asunto: str, cuerpo: bytes) -> None:
    msg = email.message.EmailMessage()
    msg["From"], msg["To"], msg["Subject"] = "ana@paasnet.lan", LISTA, asunto
    msg.set_content(cuerpo.decode())
    with smtplib.SMTP(IP_MAIL, 587, timeout=20) as smtp:
        smtp.starttls(context=contexto_tls())
        smtp.login("ana@paasnet.lan", leer_env()["MAIL_PASSWORD"])
        smtp.send_message(msg)


def _buscar_en_bandeja_de_beto(asunto: str, segundos: int) -> bytes | None:
    """Devuelve el mensaje completo si llega a beto antes del limite, o None."""
    limite = time.time() + segundos
    while time.time() < limite:
        with imaplib.IMAP4_SSL(IP_MAIL, 993, ssl_context=contexto_tls(), timeout=20) as imap:
            imap.login("beto@paasnet.lan", leer_env()["MAIL_PASSWORD"])
            imap.select("INBOX")
            _, ids = imap.search(None, "SUBJECT", f'"{asunto}"')
            if ids[0]:
                _, datos = imap.fetch(ids[0].split()[0], "(RFC822)")
                return datos[0][1]
        time.sleep(1)
    return None


def probar_schleuder() -> str:
    """ana cifra para la lista; beto recibe la copia re-cifrada para EL y la descifra.

    Ademas comprueba dos garantias: el contenido nunca viaja en claro entre la lista y
    beto, y la lista rechaza un mensaje sin cifrar (send_encrypted_only).
    """
    assert GNUPG_DEMO.exists(), "falta compose/schleuder/setup-demo.sh"
    sd = ["docker", "exec", "paas-schleuder", "schleuder-cli"]
    llaves = ejecutar(*sd, "keys", "list", LISTA)
    huella_lista = next(l.split()[0] for l in llaves.splitlines() if LISTA in l)
    _gpg("--import", entrada=ejecutar(*sd, "keys", "export", LISTA, huella_lista).encode())

    # 1) Mensaje cifrado (y firmado por ana) para la llave de la lista.
    secreto = f"secreto-{uuid.uuid4().hex[:10]}"
    asunto = f"lista-{uuid.uuid4().hex[:8]}"
    cifrado = _gpg("--armor", "--local-user", "ana@paasnet.lan", "--sign", "--encrypt",
                   "--recipient", LISTA, entrada=f"El dato es {secreto}\n".encode())
    _enviar_como_ana(asunto, cifrado)

    crudo = _buscar_en_bandeja_de_beto(asunto, 20)
    assert crudo, "el mensaje de la lista no llego a beto"
    assert secreto.encode() not in crudo, "el contenido viajo EN CLARO hasta beto"
    msg = email.message_from_bytes(crudo)
    cifra_beto = next((p.get_payload(decode=True) for p in msg.walk()
                       if p.get_payload(decode=True) and b"BEGIN PGP MESSAGE" in p.get_payload(decode=True)), None)
    assert cifra_beto, "la copia de beto no viene cifrada con OpenPGP"
    claro = _gpg("--decrypt", entrada=cifra_beto)
    assert secreto.encode() in claro, "beto no pudo recuperar el contenido original"

    # 2) Un mensaje SIN cifrar debe ser rechazado por la lista.
    asunto2 = f"enclaro-{uuid.uuid4().hex[:8]}"
    _enviar_como_ana(asunto2, b"mensaje sin cifrar")
    assert _buscar_en_bandeja_de_beto(asunto2, 8) is None, "la lista reenvio un mensaje sin cifrar"

    return "ana -> lista -> beto: llegó cifrado, beto lo descifró; el texto plano fue rechazado"


def probar_git() -> str:
    """Gitea (extra): un `git push` crea un repositorio por HTTPS y un `git clone` lo recupera igual."""
    env = leer_env()
    usuario, clave = "paasadmin", env["GIT_ADMIN_PASSWORD"]
    _, cuerpo = _https("git.paasnet.lan", "/api/v1/version", IP_WWW)
    version = json.loads(cuerpo.split(b"\r\n\r\n", 1)[1])["version"]

    autorizacion = "Authorization: Basic " + b64encode(f"{usuario}:{clave}".encode()).decode()
    entorno = {  # la clave viaja por variables de entorno, no por la linea de comandos
        **os.environ,
        "GIT_CONFIG_COUNT": "3",
        "GIT_CONFIG_KEY_0": "http.extraHeader", "GIT_CONFIG_VALUE_0": autorizacion,
        "GIT_CONFIG_KEY_1": "http.sslCAInfo", "GIT_CONFIG_VALUE_1": str(CA),
        "GIT_CONFIG_KEY_2": "http.curloptResolve", "GIT_CONFIG_VALUE_2": f"git.paasnet.lan:443:{IP_WWW}",
        "GIT_TERMINAL_PROMPT": "0",
    }
    repo = f"prueba-{uuid.uuid4().hex[:8]}"
    url = f"https://git.paasnet.lan/{usuario}/{repo}.git"
    contenido = f"hola desde check_services {uuid.uuid4().hex}\n"

    def git(*args: str, cwd: str) -> None:
        r = subprocess.run(["git", *args], cwd=cwd, env=entorno, capture_output=True, text=True, timeout=60)
        assert r.returncode == 0, f"git {args[0]}: {(r.stdout + r.stderr).strip()[-200:]}"

    try:
        with tempfile.TemporaryDirectory() as origen, tempfile.TemporaryDirectory() as copia:
            git("init", "-q", "-b", "main", cwd=origen)
            git("config", "user.name", "check", cwd=origen)
            git("config", "user.email", "check@paasnet.lan", cwd=origen)
            (Path(origen) / "prueba.txt").write_text(contenido)
            git("add", ".", cwd=origen)
            git("commit", "-q", "-m", "prueba", cwd=origen)
            git("push", "-q", url, "main", cwd=origen)
            git("clone", "-q", url, copia + "/r", cwd=copia)
            assert (Path(copia) / "r" / "prueba.txt").read_text() == contenido, "el contenido clonado no coincide"
    finally:  # borra el repositorio de prueba por la API (la clave va por stdin, no por argv)
        subprocess.run(
            ["curl", "-sS", "-m", "20", "--cacert", str(CA), "--resolve", f"git.paasnet.lan:443:{IP_WWW}",
             "-X", "DELETE", "-K", "-", f"https://git.paasnet.lan/api/v1/repos/{usuario}/{repo}"],
            input=f'user = "{usuario}:{clave}"\n', capture_output=True, text=True, timeout=30)
    return f"Gitea {version}; push y clone por HTTPS correctos (contenido identico)"


PRUEBAS = {
    "dns": probar_dns,
    "www": probar_www,
    "owncloud": probar_owncloud,
    "dhcp": probar_dhcp,
    "mail": probar_mail,
    "schleuder": probar_schleuder,
    "git": probar_git,          # servicio extra
}


def main() -> int:
    elegidas = sys.argv[1:] or list(PRUEBAS)
    desconocidas = [n for n in elegidas if n not in PRUEBAS]
    if desconocidas:
        print(f"Servicios desconocidos: {desconocidas}. Validos: {list(PRUEBAS)}")
        return 2
    fallos = 0
    for nombre in elegidas:
        try:
            detalle = PRUEBAS[nombre]()
            print(f"[ OK ] {nombre:<9} {detalle}")
        except Exception as e:  # noqa: BLE001 - se informa cualquier causa y se sigue
            fallos += 1
            print(f"[FALLA] {nombre:<9} {type(e).__name__}: {e}")
    print(f"\n{len(elegidas) - fallos}/{len(elegidas)} servicios correctos")
    return 1 if fallos else 0


if __name__ == "__main__":
    sys.exit(main())
