# NymVPN daemon + privoxy in one container. The VPN tunnel exists only inside this
# container's network namespace, so the host's own traffic is never affected.
# The two .deb files are downloaded and checksum-verified by install.sh before the build.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      adduser libdbus-1-3 libmnl0 libnftnl11 nftables iproute2 ca-certificates curl privoxy \
    && rm -rf /var/lib/apt/lists/*
COPY nym-vpnd_*_amd64.deb nym-vpnc_*_amd64.deb /tmp/
RUN dpkg --force-depends -i /tmp/nym-vpnd_*_amd64.deb /tmp/nym-vpnc_*_amd64.deb; rm /tmp/*.deb
COPY privoxy.conf /etc/privoxy/home.conf
COPY start.sh /usr/local/bin/start.sh
CMD ["/usr/local/bin/start.sh"]
