#!/usr/bin/env python3
"""Puente TCP entre la VPN y el CMS de Kubernetes.

El servidor de AWS (nginx) necesita llegar al CMS, que vive en una red privada de esta laptop
(10.10.10.13). Este puente escucha en la IP que la VPN le da a la laptop (10.9.0.10) y reenvia
cada conexion al CMS. No descifra nada: copia bytes, asi el TLS llega intacto hasta Traefik.

    Internet -> AWS nginx -> VPN -> 10.9.0.10:8443 -> [este puente] -> 10.10.10.13:443

Uso:   ./scripts/cms_forward.py                       # valores por defecto
       ./scripts/cms_forward.py --bind 10.9.0.10 --port 8443 --dest 10.10.10.13:443

Si la VPN aun no asigno la IP, reintenta cada pocos segundos hasta que aparezca.
Solo usa la biblioteca estandar de Python.
"""
from __future__ import annotations

import argparse
import asyncio
import logging

log = logging.getLogger("cms_forward")


async def copiar(origen: asyncio.StreamReader, destino: asyncio.StreamWriter) -> None:
    """Copia bytes de un lado al otro hasta que alguno cierre."""
    try:
        while datos := await origen.read(65536):
            destino.write(datos)
            await destino.drain()
    except (ConnectionError, asyncio.CancelledError):
        pass
    finally:
        destino.close()


async def atender(cliente_r: asyncio.StreamReader, cliente_w: asyncio.StreamWriter,
                  host: str, puerto: int) -> None:
    """Una conexion entrante: abrir la conexion hacia el CMS y copiar en ambos sentidos."""
    origen = cliente_w.get_extra_info("peername")
    try:
        cms_r, cms_w = await asyncio.wait_for(asyncio.open_connection(host, puerto), timeout=5)
    except (OSError, asyncio.TimeoutError) as e:
        log.warning("no se pudo conectar con el CMS %s:%s (%s)", host, puerto, e)
        cliente_w.close()
        return
    log.info("conexion de %s -> %s:%s", origen, host, puerto)
    await asyncio.gather(copiar(cliente_r, cms_w), copiar(cms_r, cliente_w))


async def servir(bind: str, puerto: int, host: str, destino: int) -> None:
    while True:
        try:
            servidor = await asyncio.start_server(
                lambda r, w: atender(r, w, host, destino), bind, puerto, reuse_address=True)
        except OSError as e:
            # Sin la IP de la VPN, asyncio lanza "could not bind on any address" (sin errno), por eso
            # no se filtra por codigo: cualquier fallo al escuchar se reintenta hasta que aparezca la IP.
            log.info("esperando a que la VPN asigne %s (%s)", bind, e)
            await asyncio.sleep(5)
            continue
        log.info("escuchando en %s:%s -> %s:%s", bind, puerto, host, destino)
        async with servidor:
            await servidor.serve_forever()


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--bind", default="10.9.0.10", help="IP de la VPN donde escuchar")
    ap.add_argument("--port", type=int, default=8443, help="puerto donde escuchar")
    ap.add_argument("--dest", default="10.10.10.13:443", help="host:puerto del CMS")
    args = ap.parse_args()
    host, _, destino = args.dest.partition(":")
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s", datefmt="%H:%M:%S")
    try:
        asyncio.run(servir(args.bind, args.port, host, int(destino or 443)))
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
