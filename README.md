# mikrotik-yggdrasil

[Yggdrasil](https://yggdrasil-network.github.io/) в контейнере для MikroTik.
Работает на RouterOS 7 с пакетом `container`, на arm64, arm и x86 (CHR).

Образ лежит в GitHub Container Registry:

```
ghcr.io/kernelorg/mikrotik-yggdrasil:latest
```

Каждая версия совпадает с версией Yggdrasil (например, `0.5.15`). Новые релизы
upstream подхватываются и собираются автоматически.

## Быстрый старт через /app

Если у вас RouterOS 7.22 или новее, проще всего поставить Yggdrasil из нашего
магазина приложений:

```
/app/settings set app-store-urls="https://raw.githubusercontent.com/kernelorg/mikrotik-apps/main/apps.yaml"
```

Найдите `yggdrasil` в списке приложений (`/app` или WebFig) и задайте пиры
в переменной `YGG_PEERS`. Без пиров нода ни к кому не подключится:

```
/app/set yggdrasil environment="yggdrasil:YGG_PEERS=tls://yggdrasil.neilalexander.dev:64648 tls://ygg2.mk16.de:1338"
```

Пиры перечисляются через пробел или `;`, но не через запятую: запятой RouterOS
разделяет сами переменные. Пиры поближе к себе можно выбрать на
[publicpeers.neilalexander.dev](https://publicpeers.neilalexander.dev/).

## Ручная установка

Если `/app` нет или хочется всё настроить самому, контейнер ставится обычным
способом. Сначала сеть для контейнера:

```
/interface/veth/add name=veth-ygg address=172.17.0.2/24 gateway=172.17.0.1
/interface/bridge/add name=containers
/ip/address/add address=172.17.0.1/24 interface=containers
/interface/bridge/port/add bridge=containers interface=veth-ygg
/ip/firewall/nat/add chain=srcnat action=masquerade src-address=172.17.0.0/24
```

Потом сам контейнер. Том `/var/lib/yggdrasil` обязателен: там хранится ключ
ноды, и от него зависит её адрес.

```
/container/mounts/add list=YGG src=disk1/yggdrasil dst=/var/lib/yggdrasil
/container/config/set registry-url=https://ghcr.io tmpdir=disk1/tmp
/container/add remote-image=kernelorg/mikrotik-yggdrasil:latest interface=veth-ygg \
    root-dir=disk1/images/yggdrasil mountlists=YGG name=yggdrasil logging=yes \
    start-on-boot=yes
/container/start yggdrasil
```

Если роутер не может скачать образ из registry, возьмите tar-архив под свою
архитектуру со страницы [релизов](https://github.com/kernelorg/mikrotik-yggdrasil/releases),
загрузите его на роутер и укажите `file=` вместо `remote-image=`.

При первом запуске создаётся конфиг `disk1/yggdrasil/yggdrasil.conf`. Впишите
в него пиры и перезапустите контейнер. Проверить, что всё работает:

```
/container/shell yggdrasil cmd="yggdrasilctl getself"
/container/shell yggdrasil cmd="yggdrasilctl getpeers"
```

## Доступ к Yggdrasil с роутера и из локальной сети

У каждой ноды есть свой адрес вида `2xx:…` и подсеть `3xx:…::/64`. Их видно
в логе контейнера при старте. Чтобы ходить в сеть Yggdrasil не только из
контейнера, добавьте контейнеру IPv6 и маршрут через него:

```
/interface/veth/set veth-ygg address=172.17.0.2/24,fd17::2/64 gateway6=fd17::1
/ipv6/address/add address=fd17::1/64 interface=containers advertise=no
/ipv6/route/add dst-address=200::/7 gateway=fd17::2
```

Теперь сеть доступна с самого роутера. Чтобы устройства в LAN тоже получили
адреса Yggdrasil, раздайте им подсеть ноды (подставьте свою):

```
/ipv6/address/add address=3xx:xxxx:xxxx:xxxx::1/64 interface=bridge-lan advertise=yes
```

Учтите, что Yggdrasil не работает как firewall: любой узел сети может достучаться
до ваших адресов `200::/7`. Закройте входящие соединения из `200::/7` в LAN
правилом в `/ipv6/firewall/filter`, оставив `established,related`.

Если в логе контейнера есть `cannot enable IPv6 forwarding`, RouterOS не дал
включить маршрутизацию внутри контейнера. Тогда сеть Yggdrasil будет доступна
только самому контейнеру.

## Настройки

Контейнер ищет конфиг в `/etc/yggdrasil/yggdrasil.conf`. Если его там нет,
то берёт `/var/lib/yggdrasil/yggdrasil.conf`, а при первом запуске создаёт его.
Если пишете конфиг сами, оставьте в нём строку
`PrivateKeyPath: /var/lib/yggdrasil/private.pem`, иначе адрес будет меняться
при каждом перезапуске.

Переменные окружения обычно не нужны, но есть:

- `YGG_PEERS`: пиры, заменяют `Peers` из конфига. Так их проще менять, чем
  редактировать конфиг;
- `YGG_LISTEN`: то же для `Listen`, например `tls://0.0.0.0:9001`;
- `YGG_LOGLEVEL`: уровень логов, по умолчанию `info`;
- `YGG_IPV6_FORWARDING=0`: не включать IPv6 forwarding в контейнере;
- `YGG_CONF`, `YGG_KEY`: другие пути к конфигу и ключу.

## Сборка

Образ собирает GitHub Actions. Раз в сутки он проверяет, не вышел ли новый
релиз [yggdrasil-go](https://github.com/yggdrasil-network/yggdrasil-go/releases),
и если вышел, публикует образ и релиз. Собрать конкретную версию можно вручную:
Actions → Build and release → Run workflow.

Локально нужен Docker с buildx:

```
docker buildx build --platform linux/arm64 --build-arg YGGDRASIL_VERSION=0.5.15 \
    --output type=docker,dest=yggdrasil-arm64.tar .
```

## Лицензия

Yggdrasil распространяется под [LGPLv3](https://github.com/yggdrasil-network/yggdrasil-go/blob/develop/LICENSE).
