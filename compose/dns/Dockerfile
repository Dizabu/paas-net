# BIND 9 autoritativo para paasnet.lan, sobre la imagen Debian que ya existe localmente.
FROM debian:trixie-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends bind9 bind9-dnsutils \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /run/named /var/cache/bind \
 && chown bind:bind /run/named /var/cache/bind
COPY named.conf /etc/bind/named.conf
EXPOSE 53/udp 53/tcp
# -g: en primer plano y con logs a stderr (docker logs); -u: bajar privilegios al usuario bind
CMD ["named", "-g", "-u", "bind", "-c", "/etc/bind/named.conf"]
