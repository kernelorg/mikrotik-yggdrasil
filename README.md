# mikrotik-yggdrasil

**English** | [Русский](README.ru.md) | [Українська](README.uk.md) | [Polski](README.pl.md)

[Yggdrasil](https://yggdrasil-network.github.io/) node for MikroTik RouterOS 7
containers. Architectures: arm64, arm (v7), x86 (amd64).

```
ghcr.io/kernelorg/mikrotik-yggdrasil:latest
```

Image versions follow [yggdrasil-go](https://github.com/yggdrasil-network/yggdrasil-go/releases)
releases; new releases are built automatically.

## Install from the app store (RouterOS 7.22+)

```
/app/settings set app-store-urls="https://raw.githubusercontent.com/kernelorg/mikrotik-apps/main/apps.yaml"
```

Install `yggdrasil`. Peers are preset in `YGG_PEERS`; to change them:

```
/app/set yggdrasil environment="yggdrasil:YGG_PEERS=tls://yggdrasil.neilalexander.dev:64648 tls://ygg2.mk16.de:1338"
```

## Manual install

```
/interface/veth/add name=veth-ygg address=172.17.0.2/24,fd18::2/64 gateway=172.17.0.1 gateway6=fd18::1
/interface/bridge/add name=containers
/ip/address/add address=172.17.0.1/24 interface=containers
/ipv6/address/add address=fd18::1/64 interface=containers advertise=no
/interface/bridge/port/add bridge=containers interface=veth-ygg
/ip/firewall/nat/add chain=srcnat action=masquerade src-address=172.17.0.0/24

/container/mounts/add list=YGG src=disk1/yggdrasil dst=/var/lib/yggdrasil
/container/envs/add list=YGG key=YGG_PEERS value="tls://yggdrasil.neilalexander.dev:64648 tls://ygg2.mk16.de:1338"
/container/config/set registry-url=https://ghcr.io tmpdir=disk1/tmp
/container/add remote-image=kernelorg/mikrotik-yggdrasil:latest interface=veth-ygg \
    root-dir=disk1/images/yggdrasil mountlists=YGG envlists=YGG name=yggdrasil \
    logging=yes start-on-boot=yes
/container/start yggdrasil
```

Without registry access, download `mikrotik-yggdrasil-<version>-<arch>.tar` from
[Releases](https://github.com/kernelorg/mikrotik-yggdrasil/releases) and use
`file=` instead of `remote-image=`.

```
/container/shell yggdrasil cmd="yggdrasilctl getpeers"
/container/shell yggdrasil cmd="yggdrasilctl getself"
```

The node address (`2xx:…`) and subnet (`3xx:…::/64`) are printed in the log at start.

## Access from the router and the LAN

Route `200::/7` to the container (with `/app` the interface is `veth-app-yggdrasil`
on bridge `internal`; set the IPv6 address on it the same way and make sure the
veth is a port of that bridge):

```
/ipv6/route/add dst-address=200::/7 gateway=fd18::2
```

Hand the node subnet to a separate IPv6-only VLAN (VLAN 9 here, replace
`<subnet>` with the node subnet without `/64`, e.g. `300:adaa:d543:4b3b::`):

```
/interface/vlan/add interface=bridge name=vlan9-ygg vlan-id=9
/ipv6/address/add address=<subnet>1/64 interface=vlan9-ygg advertise=yes
/ipv6/nd/add interface=vlan9-ygg
/ipv6/firewall/filter/add chain=forward in-interface=vlan9-ygg dst-address=200::/7 action=accept \
    place-before=[find comment="defconf: drop everything else not coming from LAN"]
/ipv6/firewall/filter/add chain=forward in-interface=vlan9-ygg action=reject reject-with=icmp-no-route \
    place-before=[find comment="defconf: drop everything else not coming from LAN"]
```

DNS for the VLAN through RA: `/ipv6/nd/set [find interface=vlan9-ygg] advertise-dns=yes dns=<DNS server in 200::/7>`.

The container routes the subnet's return traffic back to its IPv6 gateway
(log: `entrypoint: route <subnet>/64 via fd18::1`). Yggdrasil is not a firewall:
any node can reach your addresses, so keep inbound `200::/7` closed in
`/ipv6/firewall/filter`.

Ping from the router: `/ping <2xx address> src-address=<subnet>1`.

## Configuration

| Variable | Default | |
|----------|---------|-|
| `YGG_PEERS` | — | peers, separated by spaces or `;` (not commas); replaces `Peers` from the config |
| `YGG_LISTEN` | — | listen addresses, e.g. `tls://0.0.0.0:9001`; replaces `Listen` |
| `YGG_IPV6_FORWARDING` | `1` | IPv6 forwarding and the subnet return route |
| `YGG_LOGLEVEL` | `info` | |
| `YGG_CONF`, `YGG_KEY` | see below | other config and key paths |

Config file (HJSON): `/etc/yggdrasil/yggdrasil.conf` if mounted, otherwise
`/var/lib/yggdrasil/yggdrasil.conf`, created on first start and editable. Keep
`PrivateKeyPath: /var/lib/yggdrasil/private.pem` in it, otherwise the address
changes on every restart.

Public peers: [publicpeers.neilalexander.dev](https://publicpeers.neilalexander.dev/).
A peer URI may pin the peer key: `tls://host:port?key=<hex>`. In the RouterOS
terminal type `?` as `\?`.

## License

Container files: [MIT](LICENSE). Yggdrasil is distributed under
[LGPLv3](https://github.com/yggdrasil-network/yggdrasil-go/blob/develop/LICENSE).
