# mikrotik-yggdrasil

[English](README.md) | [Русский](README.ru.md) | **Українська** | [Polski](README.pl.md)

Вузол [Yggdrasil](https://yggdrasil-network.github.io/) для контейнерів MikroTik
RouterOS 7. Архітектури: arm64, arm (v7), x86 (amd64).

```
ghcr.io/kernelorg/mikrotik-yggdrasil:latest
```

Версія образу збігається з релізом [yggdrasil-go](https://github.com/yggdrasil-network/yggdrasil-go/releases),
нові релізи збираються автоматично.

## Встановлення з магазину застосунків (RouterOS 7.22+)

```
/app/settings set app-store-urls="https://raw.githubusercontent.com/kernelorg/mikrotik-apps/main/apps.yaml"
```

Встановіть `yggdrasil`. Піри вже задані в `YGG_PEERS`, змінити їх:

```
/app/set yggdrasil environment="yggdrasil:YGG_PEERS=tls://yggdrasil.neilalexander.dev:64648 tls://ygg2.mk16.de:1338"
```

## Встановлення вручну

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

Без доступу до registry завантажте `mikrotik-yggdrasil-<версія>-<arch>.tar` з
[Releases](https://github.com/kernelorg/mikrotik-yggdrasil/releases) і вкажіть
`file=` замість `remote-image=`.

```
/container/shell yggdrasil cmd="yggdrasilctl getpeers"
/container/shell yggdrasil cmd="yggdrasilctl getself"
```

Адреса вузла (`2xx:…`) і підмережа (`3xx:…::/64`) виводяться в лог під час запуску.

## Доступ із роутера та з LAN

Маршрут `200::/7` у контейнер (під час встановлення через `/app` інтерфейс
називається `veth-app-yggdrasil` на мосту `internal`; IPv6-адреса на ньому
задається так само, і veth має бути портом цього мосту):

```
/ipv6/route/add dst-address=200::/7 gateway=fd18::2
```

Роздача підмережі вузла в окремий VLAN лише з IPv6 (тут VLAN 9, замість
`<subnet>` підставте підмережу вузла без `/64`, наприклад `300:adaa:d543:4b3b::`):

```
/interface/vlan/add interface=bridge name=vlan9-ygg vlan-id=9
/ipv6/address/add address=<subnet>1/64 interface=vlan9-ygg advertise=yes
/ipv6/nd/add interface=vlan9-ygg
/ipv6/firewall/filter/add chain=forward in-interface=vlan9-ygg dst-address=200::/7 action=accept \
    place-before=[find comment="defconf: drop everything else not coming from LAN"]
/ipv6/firewall/filter/add chain=forward in-interface=vlan9-ygg action=reject reject-with=icmp-no-route \
    place-before=[find comment="defconf: drop everything else not coming from LAN"]
```

DNS для VLAN через RA: `/ipv6/nd/set [find interface=vlan9-ygg] advertise-dns=yes dns=<DNS-сервер у 200::/7>`.

Зворотний трафік підмережі контейнер надсилає на свій IPv6-шлюз (у лозі:
`entrypoint: route <subnet>/64 via fd18::1`). Yggdrasil не є firewall: будь-який
вузол мережі може дістатися ваших адрес, тримайте вхідні з `200::/7` закритими в
`/ipv6/firewall/filter`.

Пінг із роутера: `/ping <адреса 2xx> src-address=<subnet>1`.

## Налаштування

| Змінна | За замовчуванням | |
|--------|------------------|-|
| `YGG_PEERS` | — | піри через пробіл або `;` (не через кому); замінюють `Peers` із конфігу |
| `YGG_LISTEN` | — | адреси для вхідних, наприклад `tls://0.0.0.0:9001`; замінюють `Listen` |
| `YGG_IPV6_FORWARDING` | `1` | IPv6 forwarding і зворотний маршрут підмережі |
| `YGG_LOGLEVEL` | `info` | |
| `YGG_CONF`, `YGG_KEY` | див. нижче | інші шляхи до конфігу та ключа |

Конфіг (HJSON): `/etc/yggdrasil/yggdrasil.conf`, якщо змонтований, інакше
`/var/lib/yggdrasil/yggdrasil.conf` — створюється під час першого запуску, його
можна редагувати. Залиште в ньому `PrivateKeyPath: /var/lib/yggdrasil/private.pem`,
інакше адреса змінюватиметься після кожного перезапуску.

Публічні піри: [publicpeers.neilalexander.dev](https://publicpeers.neilalexander.dev/).
В URI піра можна закріпити його ключ: `tls://host:port?key=<hex>`. У терміналі
RouterOS `?` вводиться як `\?`.

## Ліцензія

Файли контейнера: [MIT](LICENSE). Yggdrasil поширюється під
[LGPLv3](https://github.com/yggdrasil-network/yggdrasil-go/blob/develop/LICENSE).
