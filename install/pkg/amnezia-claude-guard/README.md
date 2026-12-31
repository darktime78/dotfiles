# amnezia-claude-guard 3.0.0

Служба `systemd` для **Arch Linux** на `nftables`. Трафик к Claude / Anthropic с хоста и из Docker-контейнеров выходит **только через интерфейс туннеля AmneziaVPN** (по умолчанию `amn0`). Если туннель не поднят или трафик пошёл через другой интерфейс, соединение сразу отклоняется.

## Как это работает

* **Опубликованные диапазоны Anthropic** блокируются всегда, без DNS: `160.79.104.0/23`, `153.61.224.0/22` и `2607:6bc0::/48`. По данным Anthropic, они покрывают Claude API, Console и claude.ai ([список](https://platform.claude.com/docs/en/api/ip-addresses)). Защита работает с первой секунды, даже если DNS недоступен.
* **Остальные домены** (`claude.com`, `platform.claude.com`, `downloads.claude.ai` и другие из `DOMAINS`) регулярно резолвятся. Найденные адреса блокируются точечно (/32, /128), без расширения до /24, поэтому соседние сайты на Cloudflare и Google не страдают. Адреса сохраняются на диск и подгружаются при следующем запуске.
* **Цепочки `output` и `forward`**: первая закрывает трафик самого хоста (браузер, `curl`, контейнеры с `--network host`), вторая — контейнеры в bridge-сетях Docker (`docker0`, `br-*`).
* **Самовосстановление.** Служба следит за `nft monitor` и раз в `CHECK_INTERVAL` секунд проверяет таблицу. Если правила снесли (`systemctl restart nftables`, `nft flush ruleset`), они восстанавливаются за доли секунды.
* **Атомарность.** Таблица и наборы адресов заменяются одной транзакцией `nft`, промежутка без защиты не бывает.
* **Запуск до сети.** Правила ставятся до `network-pre.target`, ещё до подключения к сети при загрузке.

## Установка

```bash
tar -xzf amnezia-claude-guard-3.0.0.tar.gz
cd amnezia-claude-guard-3.0.0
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
