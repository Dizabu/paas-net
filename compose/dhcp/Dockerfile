# Servidor DHCP (ISC dhcpd) sobre la imagen Debian local.
FROM debian:trixie-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends isc-dhcp-server \
 && rm -rf /var/lib/apt/lists/* \
 && touch /var/lib/dhcp/dhcpd.leases
COPY dhcpd.conf /etc/dhcp/dhcpd.conf
EXPOSE 67/udp
# -f -d: primer plano y log por stderr; escucha solo en eth0 (la red paasnet-compose)
CMD ["dhcpd", "-f", "-d", "--no-pid", "-cf", "/etc/dhcp/dhcpd.conf", "eth0"]
