# Schleuder (lista de correo cifrada con OpenPGP) + Postfix como MTA propio.
# Postfix recibe el correo de lists.paasnet.lan y se lo entrega a Schleuder por una tuberia
# (pipe); Schleuder descifra, vuelve a cifrar para cada suscriptor y lo reenvia por
# Postfix al servidor de correo (mail.paasnet.lan).
FROM debian:trixie-slim

ENV DEBIAN_FRONTEND=noninteractive
RUN echo "postfix postfix/main_mailer_type select Internet Site" | debconf-set-selections \
 && echo "postfix postfix/mailname string lists.paasnet.lan" | debconf-set-selections \
 && apt-get update \
 && apt-get install -y --no-install-recommends postfix schleuder schleuder-cli gnupg openssl \
 && rm -rf /var/lib/apt/lists/*

# --- Postfix
#  - relay_domains + transport_maps: todo lo dirigido a lists.paasnet.lan va al transporte "schleuder".
#  - relayhost: lo que Schleuder envia (copias cifradas) se entrega al servidor de correo.
#  - mynetworks: acepta de la red de Compose (el servidor de correo y las pruebas).
#  - maillog_file: los registros salen por stdout, asi `docker logs` los muestra.
RUN postconf -e "myhostname = lists.paasnet.lan" \
 && postconf -e "mydestination = localhost" \
 && postconf -e "inet_interfaces = all" \
 && postconf -e "inet_protocols = ipv4" \
 && postconf -e "mynetworks = 127.0.0.0/8, 172.30.0.0/24" \
 && postconf -e "relay_domains = lists.paasnet.lan" \
 && postconf -e "relay_recipient_maps =" \
 && postconf -e "transport_maps = hash:/etc/postfix/transport" \
 && postconf -e "schleuder_destination_recipient_limit = 1" \
 && postconf -e "relayhost = [172.30.0.25]:25" \
 && postconf -e "maillog_file = /dev/stdout" \
 && echo "lists.paasnet.lan  schleuder:" > /etc/postfix/transport \
 && postmap /etc/postfix/transport \
 && printf 'schleuder unix - n n - - pipe\n  flags=DRhu user=schleuder argv=/usr/bin/schleuder work ${recipient}\n' >> /etc/postfix/master.cf

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh \
 && mkdir -p /var/log/schleuder/lists /var/lib/schleuder/lists \
 && chown -R schleuder:schleuder /var/log/schleuder /var/lib/schleuder

EXPOSE 25
ENTRYPOINT ["/entrypoint.sh"]
