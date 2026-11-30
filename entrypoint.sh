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
#                        container can route the node's 300::/64 subnet; 0 = skip.
#                        It also routes that /64 to the container's IPv6 default
#                        gateway (the router), because yggdrasil's 200::/7 route
#                        on the TUN would otherwise swallow the return traffic.
#   YGG_LOGLEVEL         yggdrasil -loglevel (default info)
#   YGG_PEERS            if set, replaces Peers from the config; URIs separated
#                        by spaces or ";" (not commas: RouterOS uses commas
#                        between environment variables), e.g.
#                        "tls://a.example:443 tls://b.example:1337"
#   YGG_LISTEN           same for Listen, e.g. "tls://0.0.0.0:9001"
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

# Replace the JSON array "$1" in the normalised config on stdin with the URIs
# from "$2" (separated by spaces or ";"). Peers and Listen are never the last
# key in -normaliseconf output, so the trailing comma is always right.
override_list() {
    awk -v key="$1" -v list="$2" '
        BEGIN {
            n = split(list, a, /[ \t;]+/); s = ""
            for (i = 1; i <= n; i++) if (a[i] != "") s = s (s == "" ? "" : ", ") "\"" a[i] "\""
        }
        skip { if ($0 ~ /^[[:space:]]*\],?[[:space:]]*$/) skip = 0; next }
        $0 ~ "^[[:space:]]*\"" key "\": \\[" {
            print "  \"" key "\": [" s "],"
            if ($0 !~ /\]/) skip = 1
            next
        }
        { print }'
}

if [ -n "${YGG_PEERS:-}${YGG_LISTEN:-}" ]; then
    case "${YGG_PEERS:-}${YGG_LISTEN:-}" in
        *\"*|*\\*) log "error: YGG_PEERS/YGG_LISTEN must not contain quotes or backslashes"; exit 1 ;;
    esac
    RUNTIME=/tmp/yggdrasil.runtime.json
    yggdrasil -useconffile "$CONF" -normaliseconf -json >"$RUNTIME.src"
    cp "$RUNTIME.src" "$RUNTIME"
    if [ -n "${YGG_PEERS:-}" ]; then
        override_list Peers "$YGG_PEERS" <"$RUNTIME" >"$RUNTIME.new" && mv "$RUNTIME.new" "$RUNTIME"
        log "peers from YGG_PEERS: $YGG_PEERS"
    fi
    if [ -n "${YGG_LISTEN:-}" ]; then
        override_list Listen "$YGG_LISTEN" <"$RUNTIME" >"$RUNTIME.new" && mv "$RUNTIME.new" "$RUNTIME"
        log "listen from YGG_LISTEN: $YGG_LISTEN"
    fi
    rm -f "$RUNTIME.src"
    CONF="$RUNTIME"
fi

if [ "${YGG_IPV6_FORWARDING:-1}" = 1 ]; then
    if sysctl -w net.ipv6.conf.all.forwarding=1 >/dev/null 2>&1 ||
       [ "$(cat /proc/sys/net/ipv6/conf/all/forwarding 2>/dev/null)" = 1 ]; then
        log "IPv6 forwarding enabled"
    else
        log "warning: cannot enable IPv6 forwarding, the node subnet will not be routed"
    fi
fi

[ -c /dev/net/tun ] || log "warning: /dev/net/tun is missing, the TUN interface will fail"

ADDRESS="$(yggdrasil -useconffile "$CONF" -address 2>/dev/null || echo '?')"
SUBNET="$(yggdrasil -useconffile "$CONF" -subnet 2>/dev/null || echo '?')"
log "config $CONF"
log "address $ADDRESS, subnet $SUBNET"

# The node subnet lives behind the router (it is handed out to a LAN there), so
# its return traffic must go back to the router, not into yggdrasil's 200::/7.
if [ "${YGG_IPV6_FORWARDING:-1}" = 1 ] && [ "$SUBNET" != '?' ]; then
    gw6="$(ip -6 route show default 2>/dev/null | awk '/^default/ { for (i = 1; i < NF; i++) if ($i == "via") { print $(i + 1); exit } }')"
    if [ -n "$gw6" ]; then
        if ip -6 route replace "$SUBNET" via "$gw6" 2>/dev/null; then
            log "route $SUBNET via $gw6"
        else
            log "warning: cannot add route $SUBNET via $gw6"
        fi
    else
        log "no IPv6 default gateway, $SUBNET is not routed back to the router"
    fi
fi

exec yggdrasil -useconffile "$CONF" -loglevel "${YGG_LOGLEVEL:-info}" "$@"
