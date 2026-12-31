# amnezia-claude-guard 3.1.0

Служба `systemd` для **Arch Linux** на `nftables`. Трафик к Claude / Anthropic с хоста и из Docker-контейнеров выходит **только через интерфейс туннеля AmneziaVPN** (по умолчанию `amn0`). Если туннель не поднят или трафик пошёл через другой интерфейс, соединение сразу отклоняется.

## Как это работает

* **Опубликованные диапазоны Anthropic** блокируются всегда, без DNS: `160.79.104.0/23`, `153.61.224.0/22` и `2607:6bc0::/48`. По данным Anthropic, они покрывают Claude API, Console и claude.ai ([список](https://platform.claude.com/docs/en/api/ip-addresses)). Защита работает с первой секунды, даже если DNS недоступен.
* **Остальные домены** (`claude.com`, `platform.claude.com`, `downloads.claude.ai` и другие из `DOMAINS`) регулярно резолвятся. Найденные адреса блокируются точечно (/32, /128), без расширения до /24, поэтому соседние сайты на Cloudflare и Google не страдают. Адреса сохраняются на диск и подгружаются при следующем запуске.
* **IPv4 и IPv6 одинаково.** Для каждого семейства свои наборы адресов, IPv6-адреса хранятся в канонической записи (RFC 5952), поэтому один адрес не попадает в набор дважды. Подробнее — в разделе «IPv6».
* **Цепочки `output` и `forward`**: первая закрывает трафик самого хоста (браузер, `curl`, контейнеры с `--network host`), вторая — контейнеры в bridge-сетях Docker (`docker0`, `br-*`).
* **Самовосстановление.** Служба следит за `nft monitor` и раз в `CHECK_INTERVAL` секунд проверяет таблицу. Если правила снесли (`systemctl restart nftables`, `nft flush ruleset`), они восстанавливаются за доли секунды.
* **Атомарность.** Таблица и наборы адресов заменяются одной транзакцией `nft`, промежутка без защиты не бывает.
* **Запуск до сети.** Правила ставятся до `network-pre.target`, ещё до подключения к сети при загрузке.

## Установка

```bash
tar -xzf amnezia-claude-guard-3.1.0.tar.gz
cd amnezia-claude-guard-3.1.0
makepkg -si        # после правки файлов: updpkgsums (pacman-contrib)

sudoedit /etc/amnezia-claude-guard.conf        # проверьте VPN_IFACES
sudo amnezia-claude-guard check-config
sudo systemctl enable --now amnezia-claude-guard.service
```

Имя интерфейса посмотрите при включённом VPN командой `ip -br link`. В AmneziaVPN протоколы AmneziaWG и WireGuard обычно создают `amn0`, XRay — `tun2`. Через пробел можно перечислить несколько интерфейсов, разрешён шаблон вида `wg*`.

## Обновление с 1.x / 2.x

С версии 3.0.0 файлы лежат по правилам Arch: `/usr/bin` и `/usr/lib/systemd/system`. Старая ссылка автозапуска указывает на удалённый файл, поэтому после `makepkg -si` выполните:

```bash
sudo systemctl reenable amnezia-claude-guard.service
sudo systemctl restart amnezia-claude-guard.service
```

Для работы `nftables.service` не нужен. Если `/etc/nftables.conf` начинается с `flush ruleset` (так в стандартном файле Arch), его загрузка очищает весь набор правил, включая правила Docker; служба восстановит свою таблицу за доли секунды, Docker — нет. В dotfiles `docker-firewall install` ставит `/etc/nftables.conf` без `flush ruleset`: там `nftables.service` нужен (входящий файрвол) и ничего чужого не трогает.

## Проверка

```bash
sudo amnezia-claude-guard status
sudo nft list table inet claude_killswitch
journalctl -u amnezia-claude-guard -f
```

Проверка блокировки:

1. Отключите VPN в AmneziaVPN.
2. Выполните на хосте и в контейнере:
   ```bash
   curl -sS -o /dev/null --max-time 5 https://api.anthropic.com && echo "УТЕЧКА" || echo "заблокировано"
   docker run --rm curlimages/curl -sS -o /dev/null --max-time 5 https://api.anthropic.com && echo "УТЕЧКА" || echo "заблокировано"
   ```
   При `ACTION="reject"` обе команды сразу завершаются ошибкой соединения, без ожидания таймаута. В `status` растут счётчики «Отклонено».
3. Включите VPN: те же команды должны пройти (вернуть HTTP-ответ).

## IPv6

Что закрывается мимо туннеля:

* опубликованный диапазон Anthropic `2607:6bc0::/48` и IPv6-адреса (AAAA) доменов из `DOMAINS`;
* **NAT64-эквиваленты** всех IPv4-адресов Claude. В сетях только с IPv6 (часть мобильных операторов, 464XLAT) провайдерский DNS64 отвечает адресом вида `64:ff9b::a04f:680a` (это 160.79.104.10), и без этого правила такой трафик ушёл бы мимо туннеля. Префикс задаётся в `NAT64_PREFIXES` (по умолчанию `64:ff9b::/96`). Свой префикс провайдера видно по ответу `dig AAAA ipv4only.arpa`;
* трафик контейнеров Docker с включённым IPv6 (`"ipv6": true` в `/etc/docker/daemon.json`) — цепочкой `forward`, как и IPv4;
* UDP (QUIC/HTTP3) — ответом ICMPv6 «запрещено администратором», поэтому клиент сразу переходит на TCP.

**Туннель без IPv6.** Многие конфиги AmneziaWG содержат только `AllowedIPs = 0.0.0.0/0`. Тогда IPv6 к Claude идёт через провайдера, и служба его отклоняет. Приложение (браузер, `curl`, Claude Code) сразу переходит на IPv4, который идёт через туннель. Служба пишет об этом в журнал:

```
ПРЕДУПРЕЖДЕНИЕ: Маршрут к Claude: IPv4 → amn0 (туннель) — разрешено; IPv6 → eth0 (мимо туннеля) — отклоняется. Туннель без IPv6: ...
```

При `ACTION="drop"` переход на IPv4 медленный (ожидание таймаута), поэтому для такой схемы оставьте `reject`. Если IPv6 нужен через VPN, добавьте `::/0` в `AllowedIPs` (сервер должен поддерживать IPv6).

Проверка по семействам при выключенном VPN:

```bash
curl -6 -sS -o /dev/null --max-time 5 https://api.anthropic.com && echo "УТЕЧКА IPv6" || echo "IPv6 заблокирован"
curl -4 -sS -o /dev/null --max-time 5 https://api.anthropic.com && echo "УТЕЧКА IPv4" || echo "IPv4 заблокирован"
sudo amnezia-claude-guard status     # строки «Маршрут IPv4/IPv6» и счётчики по семействам
```

Если у провайдера нет IPv6, `curl -6` завершится ошибкой «нет маршрута». Это тоже не утечка: в `status` будет «Маршрут IPv6: нет маршрута».

## Настройки

Все параметры описаны в `/etc/amnezia-claude-guard.conf`. Применить изменения без перезапуска:

```bash
sudo amnezia-claude-guard check-config && sudo systemctl reload amnezia-claude-guard
```

Если в новом конфиге ошибка, служба продолжает работать со старым и пишет об этом в журнал.

## Рекомендации

* **Не отключайте IPv6.** По документации Amnezia, с выключенным IPv6 кнопка подключения в AmneziaVPN может перестать работать. Отключать его и не нужно: служба закрывает IPv6-адреса Claude так же, как IPv4.
* **Телеметрия Claude Code** идёт на общие хосты Datadog, блокировать их по IP нельзя. Если она не должна уходить мимо VPN, отключите её: `export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, или в блоке `env` файла `~/.claude/settings.json`.
* **DNS Docker.** Параметр `"dns": ["1.1.1.1", "8.8.8.8"]` в `/etc/docker/daemon.json` скрывает запросы от DNS провайдера, только если туннель полный. При раздельном туннелировании такие запросы идут мимо VPN.

## Ограничения

* Блокировка работает по IP. Если домен из `DOMAINS` стоит на общем CDN, без VPN недоступны и другие сайты с тем же IP-адресом (не подсетью).
* Новый адрес домена, ещё не попавший в DNS-опрос, закрыт только если входит в опубликованные диапазоны. Для основных сервисов (API, claude.ai, Console) это так.
* Служба не направляет трафик в VPN, она только запрещает путь мимо него. Маршрутизацию задаёт AmneziaVPN: полный туннель или раздельное туннелирование, в котором есть домены Claude.

## Удаление

```bash
sudo pacman -R amnezia-claude-guard     # служба будет остановлена, правила удалены
```

`/var/lib/amnezia-claude-guard` (сохранённые адреса) можно удалить вручную.
