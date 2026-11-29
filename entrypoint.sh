#!/bin/sh
# Entrypoint for the Yggdrasil container.
#
#   /var/lib/yggdrasil/private.pem      node key (created on first start, keep it:
#                                       the key is what gives the node its address)
#   /etc/yggdrasil/yggdrasil.conf       config (a /app config or a mount); if it
#                                       is missing, /var/lib/yggdrasil/yggdrasil.conf
#                                       is generated once and used from then on
#
# Environment:
#   YGG_CONF             config path (default: see above)
#   YGG_KEY              key path (default /var/lib/yggdrasil/private.pem)
#   YGG_IPV6_FORWARDING  1 (default) sets net.ipv6.conf.all.forwarding=1 so the
#                        container can route the node's 300::/64 subnet; 0 = skip
#   YGG_LOGLEVEL         yggdrasil -loglevel (default info)
# Extra arguments are passed on to yggdrasil.
set -eu

DATA=/var/lib/yggdrasil
KEY="${YGG_KEY:-$DATA/private.pem}"
if [ -n "${YGG_CONF:-}" ]; then
    CONF="$YGG_CONF"
elif [ -f /etc/yggdrasil/yggdrasil.conf ]; then
    CONF=/etc/yggdrasil/yggdrasil.conf
else
    CONF="$DATA/yggdrasil.conf"
fi

log() { echo "entrypoint: $*"; }

mkdir -p "$DATA" "$(dirname "$KEY")" /var/run

if [ ! -s "$KEY" ]; then
    log "generating node key $KEY"
    tmp="$(mktemp)"
    yggdrasil -genconf -json >"$tmp"
    (umask 077 && yggdrasil -useconffile "$tmp" -exportkey >"$KEY.new")
    rm -f "$tmp"
    mv "$KEY.new" "$KEY"
fi

if [ ! -f "$CONF" ]; then
    log "no config found, generating $CONF"
    # Default config with the key moved out to the PEM file. Multicast discovery
    # is off: on the RouterOS container bridge there is nobody to find.
    yggdrasil -genconf |
        sed -e "s|^\([[:space:]]*\)PrivateKey:.*|\1PrivateKeyPath: $KEY|" \
            -e '/^[[:space:]]*MulticastInterfaces:/,/^[[:space:]]*\]/c\  MulticastInterfaces: []' \
        >"$CONF.new"
    mv "$CONF.new" "$CONF"
fi

if [ "${YGG_IPV6_FORWARDING:-1}" = 1 ]; then
    if sysctl -w net.ipv6.conf.all.forwarding=1 >/dev/null 2>&1; then
        log "IPv6 forwarding enabled"
    else
        log "warning: cannot enable IPv6 forwarding, the node subnet will not be routed"
    fi
fi

[ -c /dev/net/tun ] || log "warning: /dev/net/tun is missing, the TUN interface will fail"

log "config $CONF"
log "address $(yggdrasil -useconffile "$CONF" -address 2>/dev/null || echo '?')," \
    "subnet $(yggdrasil -useconffile "$CONF" -subnet 2>/dev/null || echo '?')"

exec yggdrasil -useconffile "$CONF" -loglevel "${YGG_LOGLEVEL:-info}" "$@"
