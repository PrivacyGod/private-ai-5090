#!/bin/bash
# Lock: the proxy user (privoxy) may use eth0 only to talk to the private AI network.
# Anything bound for the internet must leave through the Nym tunnel, or it is rejected.
# So if Nym is down, web search fails instead of leaking your home IP.
nft -f - <<"NFT"
table inet homelock {
  chain output {
    type filter hook output priority 0; policy accept;
    meta skuid "privoxy" oifname "eth0" ip daddr != 172.30.0.0/24 reject
    meta skuid "privoxy" oifname "eth0" meta nfproto ipv6 reject
  }
}
NFT
privoxy --user privoxy --no-daemon /etc/privoxy/home.conf &
exec nym-vpnd run-with-args
