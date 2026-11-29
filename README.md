# mikrotik-yggdrasil

Маленький образ [Yggdrasil](https://yggdrasil-network.github.io/) для контейнеров
MikroTik RouterOS 7. Собирается из исходников upstream-релизов
[yggdrasil-go](https://github.com/yggdrasil-network/yggdrasil-go/releases).

```
ghcr.io/kernelorg/mikrotik-yggdrasil:<версия>     # 0.5.15, 0.5, latest
```

| Платформа образа | `supported-archs` в RouterOS | Устройства |
|------------------|------------------------------|-----------|
| `linux/arm64`    | `arm64`                      | hAP ax², hAP ax³, RB5009, CCR2004, CCR2116 |
| `linux/arm/v7`   | `arm`                        | hAP ac², hAP ac³, RB4011 |
| `linux/amd64`    | `x86`                        | CHR, x86 |

На MIPS/PPC/TILE (hEX, hAP lite, старые CCR) RouterOS контейнеры не поддерживает.

## Что внутри и почему он маленький

* Сборка: `golang:<ver>-alpine` на архитектуре хоста, кросс-компиляция Go без QEMU,
  `CGO_ENABLED=0 -trimpath -ldflags "-s -w"`.
* Runtime: `busybox:musl` (~1 МБ, нужен для `sh`, `sysctl`, `ip`) +
  статические `yggdrasil` и `yggdrasilctl`. Образ 0.5.15 в сжатом виде: arm64 8.0 МБ, arm 8.4 МБ, x86 8.8 МБ.
* UPX сознательно не используется: упакованный бинарник распаковывается в анонимную
  память при каждом старте. Место на флеше он экономит, а ОЗУ съедает лишнее.
  На роутере память дороже.

## Файлы и переменные

| Путь | Назначение |
|------|-----------|
| `/var/lib/yggdrasil/private.pem` | ключ ноды. Создаётся при первом старте, от ключа зависит IPv6-адрес. **Положите том сюда.** |
| `/etc/yggdrasil/yggdrasil.conf` | конфиг (HJSON), если подложен извне (например, из `/app`) |
| `/var/lib/yggdrasil/yggdrasil.conf` | конфиг по умолчанию. Генерируется один раз, если `/etc/yggdrasil/yggdrasil.conf` нет |

| Переменная | По умолчанию | |
|------------|--------------|-|
| `YGG_CONF` | см. выше | путь к конфигу |
| `YGG_KEY` | `/var/lib/yggdrasil/private.pem` | путь к ключу |
| `YGG_IPV6_FORWARDING` | `1` | `sysctl net.ipv6.conf.all.forwarding=1`, чтобы маршрутизировать подсеть `300::/64` |
| `YGG_LOGLEVEL` | `info` | |

В конфиге ключ задаётся строкой `PrivateKeyPath: /var/lib/yggdrasil/private.pem`.
Если в конфиге нет ни `PrivateKey`, ни `PrivateKeyPath`, Yggdrasil генерирует
новый ключ при каждом запуске, и адрес будет меняться.

Пиры: <https://publicpeers.neilalexander.dev/> или
[public-peers](https://github.com/yggdrasil-network/public-peers).

## Установка через /app

Приложение `yggdrasil` есть в магазине
[kernelorg/mikrotik-apps](https://github.com/kernelorg/mikrotik-apps) (RouterOS 7.22+):

```
/app/settings set app-store-urls="https://raw.githubusercontent.com/kernelorg/mikrotik-apps/main/apps.yaml"
/app/edit yggdrasil yaml       # впишите Peers
```

## Установка вручную (/container)

Включённый `/system/device-mode` с `container=yes` нужен в обоих случаях.

```
/interface/veth/add name=veth-ygg address=172.17.0.2/24 gateway=172.17.0.1
/interface/bridge/add name=containers
/ip/address/add address=172.17.0.1/24 interface=containers
/interface/bridge/port/add bridge=containers interface=veth-ygg
/ip/firewall/nat/add chain=srcnat action=masquerade src-address=172.17.0.0/24

/container/mounts/add list=YGG src=disk1/yggdrasil dst=/var/lib/yggdrasil
/container/config/set registry-url=https://ghcr.io tmpdir=disk1/tmp
/container/add remote-image=kernelorg/mikrotik-yggdrasil:latest interface=veth-ygg \
    root-dir=disk1/images/yggdrasil mountlists=YGG name=yggdrasil logging=yes \
    start-on-boot=yes
/container/start yggdrasil
```

Без доступа к registry: скачайте `mikrotik-yggdrasil-<версия>-<arch>.tar` из
[релизов](https://github.com/kernelorg/mikrotik-yggdrasil/releases), загрузите на
роутер и укажите `file=disk1/mikrotik-yggdrasil-0.5.15-arm64.tar` вместо `remote-image=`.

Конфиг после первого старта лежит в `disk1/yggdrasil/yggdrasil.conf`. Впишите в него
`Peers` и перезапустите контейнер. Проверка:

```
/container/shell yggdrasil cmd="yggdrasilctl getself"
/container/shell yggdrasil cmd="yggdrasilctl getpeers"
```

### Доступ к сети Yggdrasil с роутера и из LAN

Нода получает адрес `2xx:…` и подсеть `3xx:…::/64` (их видно в логе при старте).
Чтобы сеть `200::/7` была доступна с роутера и из LAN:

```
# IPv6 между роутером и контейнером
/interface/veth/set veth-ygg address=172.17.0.2/24,fd17::2/64 gateway6=fd17::1
/ipv6/address/add address=fd17::1/64 interface=containers advertise=no
# Маршрут в Yggdrasil через контейнер
/ipv6/route/add dst-address=200::/7 gateway=fd17::2
# Подсеть ноды раздаётся в LAN (SLAAC); подставьте свою 3xx:…::/64
/ipv6/address/add address=3xx:xxxx:xxxx:xxxx::1/64 interface=bridge-lan advertise=yes
```

Обратный путь в контейнере работает через `gateway6`, а forwarding включает entrypoint
(`YGG_IPV6_FORWARDING=1`). Если в логе есть `cannot enable IPv6 forwarding`,
RouterOS не дал записать sysctl. Тогда в сеть ходит только сам контейнер.

Yggdrasil — это не firewall: адреса `200::/7` доступны всем узлам сети. Закройте
`forward` из `200::/7` в LAN в `/ipv6/firewall/filter`, оставив `established,related`.

## Сборка и релизы

`.github/workflows/release.yml`:

* **каждый день** проверяет `releases/latest` upstream. Если релиза `v<версия>`
  здесь ещё нет, собирает образ, пушит в GHCR (`<версия>`, `<major.minor>`, `latest`)
  и публикует GitHub-релиз с tar-архивами образов по архитектурам, бинарниками и `SHA256SUMS`;
* **Run workflow** собирает любую версию (`version`), `force` пересобирает существующий релиз;
* **push/PR** только собирает amd64 и прогоняет smoke-тест (TUN, адрес, сохранение ключа).

GitHub отключает cron-workflow после 60 дней без активности в репозитории. Если это
случилось, включите его заново в Actions.

Локально (нужен buildx):

```
docker buildx build --platform linux/arm64 --build-arg YGGDRASIL_VERSION=0.5.15 \
    --output type=docker,dest=ygg-arm64.tar .
```

## Лицензия

Yggdrasil распространяется под LGPLv3 с исключением для статической линковки,
см. [LICENSE upstream](https://github.com/yggdrasil-network/yggdrasil-go/blob/develop/LICENSE).
