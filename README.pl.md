# mikrotik-yggdrasil

[English](README.md) | [Русский](README.ru.md) | [Українська](README.uk.md) | **Polski**

Węzeł [Yggdrasil](https://yggdrasil-network.github.io/) dla kontenerów MikroTik
RouterOS 7. Architektury: arm64, arm (v7), x86 (amd64).

```
ghcr.io/kernelorg/mikrotik-yggdrasil:latest
```

Wersja obrazu odpowiada wydaniu [yggdrasil-go](https://github.com/yggdrasil-network/yggdrasil-go/releases),
nowe wydania są budowane automatycznie.

## Instalacja ze sklepu aplikacji (RouterOS 7.22+)

```
/app/settings set app-store-urls="https://raw.githubusercontent.com/kernelorg/mikrotik-apps/main/apps.yaml"
```

Zainstaluj `yggdrasil`. Peery są już ustawione w `YGG_PEERS`, aby je zmienić:

```
/app/set yggdrasil environment="yggdrasil:YGG_PEERS=tls://yggdrasil.neilalexander.dev:64648 tls://ygg2.mk16.de:1338"
```

## Instalacja ręczna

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

Bez dostępu do rejestru pobierz `mikrotik-yggdrasil-<wersja>-<arch>.tar` z
[Releases](https://github.com/kernelorg/mikrotik-yggdrasil/releases) i użyj
`file=` zamiast `remote-image=`.

```
/container/shell yggdrasil cmd="yggdrasilctl getpeers"
/container/shell yggdrasil cmd="yggdrasilctl getself"
```

Adres węzła (`2xx:…`) i podsieć (`3xx:…::/64`) są wypisywane w logu przy starcie.

## Dostęp z routera i z LAN

Trasa `200::/7` do kontenera (przy instalacji przez `/app` interfejs nazywa się
`veth-app-yggdrasil` na moście `internal`; adres IPv6 ustawia się na nim tak samo,
a veth musi być portem tego mostu):

```
/ipv6/route/add dst-address=200::/7 gateway=fd18::2
```

Przekazanie podsieci węzła do osobnego VLAN-u tylko z IPv6 (tutaj VLAN 9, zamiast
`<subnet>` wstaw podsieć węzła bez `/64`, np. `300:adaa:d543:4b3b::`):

```
/interface/vlan/add interface=bridge name=vlan9-ygg vlan-id=9
/ipv6/address/add address=<subnet>1/64 interface=vlan9-ygg advertise=yes
/ipv6/nd/add interface=vlan9-ygg
/ipv6/firewall/filter/add chain=forward in-interface=vlan9-ygg dst-address=200::/7 action=accept \
    place-before=[find comment="defconf: drop everything else not coming from LAN"]
/ipv6/firewall/filter/add chain=forward in-interface=vlan9-ygg action=reject reject-with=icmp-no-route \
    place-before=[find comment="defconf: drop everything else not coming from LAN"]
```

DNS dla VLAN-u przez RA: `/ipv6/nd/set [find interface=vlan9-ygg] advertise-dns=yes dns=<serwer DNS w 200::/7>`.

Ruch zwrotny podsieci kontener wysyła do swojej bramy IPv6 (w logu:
`entrypoint: route <subnet>/64 via fd18::1`). Yggdrasil nie jest firewallem: każdy
węzeł sieci może dotrzeć do twoich adresów, trzymaj ruch przychodzący z `200::/7`
zablokowany w `/ipv6/firewall/filter`.

Ping z routera: `/ping <adres 2xx> src-address=<subnet>1`.

## Konfiguracja

| Zmienna | Domyślnie | |
|---------|-----------|-|
| `YGG_PEERS` | — | peery oddzielone spacją lub `;` (nie przecinkiem); zastępują `Peers` z konfiguracji |
| `YGG_LISTEN` | — | adresy nasłuchu, np. `tls://0.0.0.0:9001`; zastępują `Listen` |
| `YGG_IPV6_FORWARDING` | `1` | przekazywanie IPv6 i trasa zwrotna podsieci |
| `YGG_LOGLEVEL` | `info` | |
| `YGG_CONF`, `YGG_KEY` | patrz niżej | inne ścieżki konfiguracji i klucza |

Plik konfiguracji (HJSON): `/etc/yggdrasil/yggdrasil.conf`, jeśli zamontowany,
w przeciwnym razie `/var/lib/yggdrasil/yggdrasil.conf` — tworzony przy pierwszym
starcie, można go edytować. Zostaw w nim `PrivateKeyPath: /var/lib/yggdrasil/private.pem`,
inaczej adres będzie się zmieniał po każdym restarcie.

Publiczne peery: [publicpeers.neilalexander.dev](https://publicpeers.neilalexander.dev/).
W URI peera można przypiąć jego klucz: `tls://host:port?key=<hex>`. W terminalu
RouterOS `?` wpisuje się jako `\?`.

## Licencja

Pliki kontenera: [MIT](LICENSE). Yggdrasil jest rozpowszechniany na licencji
[LGPLv3](https://github.com/yggdrasil-network/yggdrasil-go/blob/develop/LICENSE).
