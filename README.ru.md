# mikrotik-yggdrasil

[English](README.md) | **Русский** | [Українська](README.uk.md) | [Polski](README.pl.md)

Узел [Yggdrasil](https://yggdrasil-network.github.io/) для контейнеров MikroTik
RouterOS 7. Архитектуры: arm64, arm (v7), x86 (amd64).

```
ghcr.io/kernelorg/mikrotik-yggdrasil:latest
```

Версия образа совпадает с релизом [yggdrasil-go](https://github.com/yggdrasil-network/yggdrasil-go/releases),
новые релизы собираются автоматически.

## Установка из магазина приложений (RouterOS 7.22+)

```
/app/settings set app-store-urls="https://raw.githubusercontent.com/kernelorg/mikrotik-apps/main/apps.yaml"
```

Установите `yggdrasil`. Пиры уже заданы в `YGG_PEERS`, поменять их:

```
/app/set yggdrasil environment="yggdrasil:YGG_PEERS=tls://yggdrasil.neilalexander.dev:64648 tls://ygg2.mk16.de:1338"
```

## Ручная установка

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

Без доступа к registry скачайте `mikrotik-yggdrasil-<версия>-<arch>.tar` из
[Releases](https://github.com/kernelorg/mikrotik-yggdrasil/releases) и укажите
`file=` вместо `remote-image=`.

```
/container/shell yggdrasil cmd="yggdrasilctl getpeers"
/container/shell yggdrasil cmd="yggdrasilctl getself"
```

Адрес узла (`2xx:…`) и подсеть (`3xx:…::/64`) выводятся в лог при старте.

## Доступ с роутера и из LAN

Маршрут `200::/7` в контейнер (при установке через `/app` интерфейс называется
`veth-app-yggdrasil` на мосту `internal`; IPv6-адрес на нём задаётся так же,
и veth должен быть портом этого моста):

```
/ipv6/route/add dst-address=200::/7 gateway=fd18::2
```

Раздача подсети узла в отдельный VLAN только с IPv6 (здесь VLAN 9, вместо
`<subnet>` подставьте подсеть узла без `/64`, например `300:adaa:d543:4b3b::`):

```
/interface/vlan/add interface=bridge name=vlan9-ygg vlan-id=9
/ipv6/address/add address=<subnet>1/64 interface=vlan9-ygg advertise=yes
/ipv6/nd/add interface=vlan9-ygg
/ipv6/firewall/filter/add chain=forward in-interface=vlan9-ygg dst-address=200::/7 action=accept \
    place-before=[find comment="defconf: drop everything else not coming from LAN"]
/ipv6/firewall/filter/add chain=forward in-interface=vlan9-ygg action=reject reject-with=icmp-no-route \
    place-before=[find comment="defconf: drop everything else not coming from LAN"]
```

DNS для VLAN через RA: `/ipv6/nd/set [find interface=vlan9-ygg] advertise-dns=yes dns=<DNS-сервер в 200::/7>`.

Обратный трафик подсети контейнер отправляет на свой IPv6-шлюз (в логе:
`entrypoint: route <subnet>/64 via fd18::1`). Yggdrasil не firewall: любой узел
сети может достучаться до ваших адресов, держите входящие из `200::/7` закрытыми
в `/ipv6/firewall/filter`.

Пинг с роутера: `/ping <адрес 2xx> src-address=<subnet>1`.

## Настройка

| Переменная | По умолчанию | |
|------------|--------------|-|
| `YGG_PEERS` | — | пиры через пробел или `;` (не через запятую); заменяют `Peers` из конфига |
| `YGG_LISTEN` | — | адреса для входящих, например `tls://0.0.0.0:9001`; заменяют `Listen` |
| `YGG_IPV6_FORWARDING` | `1` | IPv6 forwarding и обратный маршрут подсети |
| `YGG_LOGLEVEL` | `info` | |
| `YGG_CONF`, `YGG_KEY` | см. ниже | другие пути к конфигу и ключу |

Конфиг (HJSON): `/etc/yggdrasil/yggdrasil.conf`, если смонтирован, иначе
`/var/lib/yggdrasil/yggdrasil.conf` — создаётся при первом старте, его можно
править. Оставьте в нём `PrivateKeyPath: /var/lib/yggdrasil/private.pem`, иначе
адрес будет меняться при каждом перезапуске.

Публичные пиры: [publicpeers.neilalexander.dev](https://publicpeers.neilalexander.dev/).
В URI пира можно закрепить его ключ: `tls://host:port?key=<hex>`. В терминале
RouterOS `?` вводится как `\?`.

## Лицензия

Файлы контейнера: [MIT](LICENSE). Yggdrasil распространяется под
[LGPLv3](https://github.com/yggdrasil-network/yggdrasil-go/blob/develop/LICENSE).
