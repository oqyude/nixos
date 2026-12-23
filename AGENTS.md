---
aliases: []
cssclasses: 
date-created: 2026-10-09T19:01
date-modified: 2026-10-15T17:42
tags: [metaagent, nixos, agents]
---
# AGENTS.md

Этот проект использует [MetaAgent](.agent/src/GUIDE.md) v3.0.0 — набор
инструкций для AI-агента.

> NixOS-конфиг домашнего флота. 6 NixOS-хостов + Android (`nix-on-droid`).
> Этот файл — то, что агент должен прочитать **до** первого изменения. Если
> задача выглядит так, что требует сломать что-то из «Подтверждённых
> инвариантов» или «Ловушек» ниже — остановиться и спросить.

## Контекст MetaAgent

| Ресурс | Путь |
|--------|------|
| Главная инструкция | `.agent/src/GUIDE.md` |
| Протоколы фаз | `.agent/src/PROTOCOLS/` |
| Команды (on-demand) | `.agent/src/COMMANDS/` |
| Шаблоны артефактов | `.agent/src/TEMPLATES/` |
| Границы (что разрешено/запрещено) | `.agent/src/BOUNDARIES.md` |
| История версий | `.agent/src/CHANGELOG.md` |
| Правила проекта (полные) | `.agent/rules/project-rules.md` |
| Слепок проекта | `.agent/context/project-state.md` |
| Анализ репозитория | `.agent/context/analysis-report.md` |
| Дорожная карта | `.agent/roadmap/sources.md` |
| Манифест задач | `.agent/tasks/manifest.json` |
| ADR (архитектурные решения) | `.agent/decisions/` |
| Пример работы | `.agent/src/WORKFLOW.md` |
| Версия | `.agent/src/VERSION` |

## Архитектура (30 секунд)

```
flake.nix
├── configurations/         ← реестр хостов (1 запись = 1 машина)
├── modules/                ← essentials + per-type (desktop/server/vds/wsl/containers/termux)
├── home/                   ← home-manager (per device-type)
├── lib/xlib/               ← чистые данные: devices, dirs, helpers
├── deploy/, secrets/ (sops), overlays/, pkgs/
└── .agent/                 ← MetaAgent state (rules, decisions, tasks, context, requests, roadmap)
```

Подробная карта: `.agent/context/project-state.md` и `.agent/context/analysis-report.md`.

## Хосты

| Attr / имя | device.type | Роль | Деплой | stateVersion | Примечание |
|---|---|---|---|---|---|
| `default` (nixos) | minimal | Шаблон / минималка | — | — | hostname `"nixos"` |
| `atoridu` | primary | Основной десктоп | — (manual) | 26.05 | xanmod, mini-PC |
| `rydiwo` | secondary | Chuwi MiniBook | deploy-rs | 26.05 | xanmod, NTFS `lamet-drive`, opencode v2 (`rydiwo.opencodes.zeroq.su`) |
| `otrecа` | vds | VPS | deploy-rs | 25.05 | Tailscale-only SSH, nftables (см. T3) |
| `sapphira` | server | Домашний сервер | deploy-rs | 25.05 | `firewall.enable = false` намеренно |
| `wsl` | wsl | WSL NixOS | — (manual) | 24.11 | на vetymae (Windows 192.168.1.100) |
| `epral` | termux | Android | — | 24.05 | nix-on-droid, через `mobile.nix` |

## Подтверждённые инварианты

> Полные формулировки (с «Где» и «Почему») — в `.agent/rules/project-rules.md` (R1).

1. **Все `outputs` флейка должны вычисляться.** `configurations/mobile.nix:12` импортировал несуществующий `lib/xlib.nix` — был сломан, `epral` не собирался. → задача T1.
2. **External-диск обязан быть смонтирован** до старта `postgresql`, `samba`, `homebox`,
   `gitea`, `navidrome`, `syncthing`, `uptime-kuma`, `immich`, `nextcloud`,
   `calibre-web`, `3x-ui`, `tape-rotation`. Гвард **жив** с 2026-10-25: `mkStorageGuard`
   отдаёт фрагмент `unitConfig` (секция `[Unit]`), а не `serviceConfig` (секция `[Service]`,
   где systemd директиву не читает). **13 юнитов / 12 сервисов**; ключ — реальное имя юнита:
   `samba-smbd`, `phpfpm-nextcloud`, `immich-server`, `podman-3xui_app`,
   `podman-taperotation-backend/-frontend` (не атрибутный путь сервиса, иначе рендерится
   фантом без `ExecStart` — инв. 11/ADR-0004). На `vds` гвард **не применяется**: у otreca нет
   `/home/oqyude/External`, данные 3x-ui лежат на корневой ФС, и живое условие пропустило бы
   `podman-3xui_app`, погасив панель. `RequiresMountsFor` нет **намеренно**: авто-монтирование
   systemd обессмыслило бы гвард. «`serviceConfig` не мержится» — ложный вывод: мержится,
   проблема была в секции. → T4/T52, ADR-0004.
3. **Сетевая граница sapphira — роутер.** 5 портов: **443, 80, 22000 (syncthing), 8443 (xray), 22 (ssh)**. `firewall.enable = false` намеренно. nginx.nix (networking.firewall) мёртв (T13). → задача T11.
4. **`100.64.0.0` = Tailscale-адрес sapphira**, назначен вручную. В `home/termux.nix:256`,
   `modules/server/nextcloud.nix:80`, `modules/server/nginx.nix:109` и `:378`,
   `modules/vds/systemd.nix:10`. → задача T12.
5. **3x-ui: панель запинена на `v3.13.0` (бандл ядра 26.12.22), ядро — состояние панели и различается по хостам** (с 2026-12-23 `v3.13.0`/26.12.22, ADR-0015; до этого `v3.12.0`/26.11.9 с 2026-12-02, ADR-0013; ещё раньше `v3.11.0`/26.10.21 с 2026-10-25, ADR-0007, и `v3.10.2` с отозванным апстримом бандлом 26.10.10). `:latest` был вектором тихого дрейфа: релиз панели молча притащил ядро 26.10.10 и сломал все REALITY-ссылки. Обновление — только с записью в `.agent/decisions/`; ядро ставится через UI и живёт в БД (R1.8). → R1.5, R1.16, ADR-0007, ADR-0013, ADR-0015, задачи T6–T10.
6. **Политику nftables на VDS задаёт `inet nixos-fw`, а не рукописная таблица.** `firewall.enable = true` генерирует
   `table inet nixos-fw` с `chain input policy drop` и явными accept'ами (80/443, 41641/udp, 22 только на `tailscale0`,
   ping, podman DNS, temp-ports). Рукописный `table inet filter` (`configurations/vds.nix:71-92`) — **вторая** base chain
   с `policy accept`: она лишь режет SYN-флуд на 80/443 и ничего не разрешает. **`policy drop` в неё добавлять нельзя:**
   drop в любой base chain финален и отрежет весь трафик VDS, включая 80/443 и tailscale-SSH. Проверено runtime-дампом
   `nft list ruleset` на otreca 2026-10-25 → задача T3 закрыта без изменения кода.
7. **sops-пути — через `config.sops.secrets.<name>.path`.** Любой `path =` override на sops-блоке делает хардкод-потребителя молча сломанным. → ADR-0001.
8. **Декларация портов ≠ runtime.** `ports` контейнера `3xui_app` применяются только при пересоздании; правка Nix без `nixos-rebuild` не меняет ничего. Проверка: `podman inspect 3xui_app --format '{{json .NetworkSettings.Ports}}'`. → R1.11, ADR-0003.
9. **`x-ui.db` не откатывать на `x-ui.db.bak.1787862834`.** Бэкап от 2026-08-27 — другая эпоха (порты 14380/14480/14910/14920, 7 клиентов). Откат убьёт рабочие 443/8443 и все 11 конфигов. → R1.12, ADR-0003.
10. **TLS терминирует панель 3x-ui, не nginx.** nginx делает только `ssl_preread` и проксирует сырой TCP; сертификат смонтирован в контейнер `ro`. TLS-терминирующий `server {}` для `pubray1.zeroq.su` перекроет stream-SNI и убьёт и панель, и REALITY. → R1.13, ADR-0003.
11. **Имя `systemd.services.<…>` должно побайтово совпадать с тем, что upstream отдал `nameValuePair`.** `escapeSystemdPath` превращает `-` в литеральную строку `\x2d`, поэтому настоящий ключ — `gitea-runner-ci\x2dsapphira` (обратный слэш, не дефис). Обе формы рендерятся в **один** файл `gitea-runner-ci-sapphira.service`, но это **два разных атрибута**: неэкранированная запись создаёт фантом без `ExecStart`, фантом выигрывает рендер, и systemd отказывается стартовать (`Service has no ExecStart=… Refusing.`). Юнит молчал 12 часов, система при этом собиралась без ошибок. Проверять только чтением файла юнита: `systemctl show gitea-runner-ci-sapphira` отдаёт **дефолты**, а не реальные значения. → R1.14, ADR-0004.
12. **`herdr.zeroq.su` — за nginx без authelia, только herdr token.** Vhost в `modules/server/nginx.nix` (правки в 4d1426c, 61ad57a, 9bf9407) обходит `authelia` subrequest. Причины: (а) `error_page 401 =302` редирект работает для GET, но POST через authelia → 500; (б) `sameOrigin()` в upstream `server/machine-security.ts:18-46` не читает `X-Forwarded-Host` → 403 `invalid_origin` на каждом cross-origin POST за reverse proxy. Auth model: `herdr_web_token` (256 бит, HttpOnly Secure SameSite=Strict, 1 год), brute-force защищён rate-limit в `server/auth.ts:18-28,53-71` (5/адрес, doubling backoff до 60s, 1024 LRU). **Maintenance:** in-place patch в `server/machine-security.ts` на sapphira (`*.orig` рядом) держится до T29 (PR в upstream с поддержкой `X-Forwarded-Host`); `herdr plugin update devswha/herdr-web-ui` перезаписывает файл. Подробности в ADR-0005 → R1.15.
13. **REALITY-fingerprint клиента = `chrome`/`firefox`/`safari`, `minClientVer` = `1.0.0`.** Ядро Xray ≥ 26.9.8 требует в ClientHello key share `X25519MLKEM768`; умеют его отдать только эти три uTLS-отпечатка. С `qq`/`edge` отказ **молчаливый**: TCP соединяется, TLS «успешен», трафика нет, в панели без ошибок. Проверено 2026-10-20: `fp=chrome` → `uConn.Verified: true` + HTTP 204, `fp=qq`/`edge` → `verified: false`. → R1.16.
14. **Правка инбаунда в UI панели не перегенерирует `config.json`.** Панель пишет конфиг только при старте контейнера и по `POST /panel/api/server/restartXrayService`; `inbounds/update` меняет БД и перезапускает xray со **старым** файлом. Для REALITY это ломает всё: UI перегенерирует ключи и `shortIds`, сервер крутит старые — ссылки не работают без ошибок. После правки: `restartXrayService` на хосте с inbound (+ на удалённой ноде), затем переподписаться. → R1.18.
15. **WARP-аутбаунд на otreca требует `domainStrategy: forceipv4`.** Пир `engage.cloudflareclient.com:2408` резолвится в IPv6, в контейнере podman IPv6-маршрута нет → весь трафик под warp-правилами роутинга (`geosite:google`, `geosite:meta`, …, `regexp:.*[.]ru$`) умирает. Симптом-обманка: REALITY-хендшейк проходит (`uConn.Verified: true`), трафика нет. → R1.17. **2026-12-02: WG-WARP на otreca мёртв** (пир пингуется, но handshake без ответа, `proxy/tun: connection timed out` с 2026-11-28), поэтому владелец заменил аутбаунд на `warp-masque` (`protocol: masque`, `162.159.198.2:443`) и перевёл на него правило в `settings.xrayTemplateConfig` — google/meta/.ru ходят через MASQUE, проверено (google 204, ya.ru/netflix 302), ошибок 0; следующей строкой остался прямой `IPv4` как фолбэк. Это состояние **БД панели**, а не Nix: rebuild его не меняет и не должен «чинить» обратно.
16. **OpenCode на sapphira — v2 (сейчас 2.4.1 из обычного nixpkgs), и у v2 три ловушки.** Пакет — `programs.opencode.package = pkgs.opencode`, без master-инпута (с 2026-11-09; вход `nixpkgs-master` удалён из flake 2026-12-02, версия следует за пином nixpkgs). Историческая справка: сразу после релиза v2 лежал только в nixpkgs master (PR #569770, влит 2026-10-19) и импортировался оттуда. **(1)** Дефолт `opencode serve` в v2 — **4097**, а nginx-vhost `opencode.zeroq.su` проксирует на 4096 ⇒ `--port 4096` обязан быть записан явно, иначе 502 без ошибок в логах opencode. **(2)** `opencode web` в v2 удалён (`serve` отдаёт и API, и web-UI). **(3)** v2-совместим только плагин `oh-my-opencode-slim` (у `oh-my-openagent` 5.1.40 нет v2-точки входа), его конфиг — `~/.config/opencode/oh-my-opencode-slim.json`, а `~/.omo/omo.jsonc` — конфиг openagent. Model id — только из `opencode models` (`MiniMax-M3.1-Flash-Preview` в реестре НЕТ ⇒ `ProviderModelNotFoundError`). **Три «тихих» поломки v2 (деплой 2026-10-21):** v2 не ставит пакеты плагинов сам (плагин молча отсутствует, в логах тишина ⇒ `home.activation.installOpencodePlugin`); MCP через `npx -y -p …` падает на первом запуске (`ENOTEMPTY`/timeout ⇒ `home.activation.warmWebpageMcp`); CLI к серверу требует `--server` **после** подкоманды и пароля (⇒ обёртка `oc`), причём флаг берут **не все** подкоманды (`run`/`attach`/`tui`/`api`/`models`/`agent` — да; `mcp`/`service`/`auth`/`serve`/`plugin` — нет ⇒ `Unrecognized flag: --server in command opencode plugin list`). → R1.19, ADR-0006.
17. **OpenCode на rydiwo — отдельный модуль `home/modules/opencode-desktop.nix`, а не переиспользование sapphira-овского.** rydiwo (secondary, Plasma 6 / Wayland) — **desktop**, поэтому конфиг берётся с **vetymae** (эталон; Windows-хост, в Nix не описан), а не с sapphira (headless): плагин `oh-my-opencode-slim@3.0.5`, 5 агентов slim на `opencode-go/deepseek-v4.1-flash`, те же 6 правил `permissions`, `webpage`-MCP выключен — **плюс** MCP `browser-control` (`@opencode-ai/browser-control@0.8.4`: npx + `home.activation.warmBrowserControlMcp` + `installBrowserControlAssets` — SKILL.md и распакованное расширение). Upstream vhost'а `rydiwo.opencodes.zeroq.su` — **tailscale** `100.92.238.19`, а **не** LAN `192.168.1.102` (DHCP-lease уже уезжал на LAMET). Egress-прокси на rydiwo **не нужен** (`opencode.ai` достижим напрямую, проверено 2026-11-06) — 3x-ui-egress sapphira здесь неприменим. **Не перенесены** (Windows-only): MCP `computer-use` (pywinauto/comtypes/UIA) и MCP `genoffice` (Electron-приложение под Windows, npm-пакета нет). Рабочий `home/modules/opencode.nix` (sapphira) **не рефакторится** — правка нового хоста не должна ломать агента владельца. → ADR-0009, T60.
18. **sops-nix создаёт каталоги-родители секретов от root (0755 root:root) и НЕ меняет владельца уже существующих.** ⇒ home-manager не может создать в них свои файлы (`ln: failed to create symbolic link … Permission denied` → `home-manager-<user>.service` = `status=1/FAILURE`, домашняя активация не применяется), а opencode не может писать `opencode.db`. На rydiwo это уронило первую пересборку 2026-11-06: `~/.config/opencode` и `~/.local/share/opencode` были созданы sops-никсом (13.10) раньше home-manager (06.11) ⇒ `root:root`. На sapphira те же каталоги создал home-manager (пользователь) — не сломано, но класс граблей тот же. Фикс: `system.activationScripts.opencodeSecretDirs` в `modules/users.nix` (root; снипет после `users`, до старта `home-manager-<user>.service`; `chown`/`install` через `|| echo` — у activate-скрипта ERR-trap, падение сделало бы активацию проваленной при уже переключённой системе). → ADR-0009.
19. **Панель 3x-ui отвечает только на свой `webDomain`, и в контейнере говорит по HTTP.** В таблице `settings` БД панели (`x-ui.db`; контейнер `3xui_app`, внутри контейнера `/etc/x-ui/x-ui.db` — bind-mount `${services-nodes}/<host>/3x-ui/db` → `/etc/x-ui`) лежат `webDomain` (otrecа: `pubray1.zeroq.su`, sapphira: `x.zeroq.su`), `webPort` (2049), `webBasePath` (`/pubray/`), `webCertFile` (пусто ⇒ TLS терминирует nginx) и `apiToken`. Запрос с чужим Host (`http://127.0.0.1:2049/pubray/...`) → **403 с пустым телом**; с `Host: <webDomain>` → 200; `https://127.0.0.1:2049` → «SSL routines::wrong version number». ⇒ рабочий путь к панели — **публичный домен** (nginx → `127.0.0.1:2049`, Host сохраняется), а `webBasePath`/`apiToken` брать **из БД в рантайме**, а не хранить константой в Nix. Юнит `3xui-reconfig.service` (`modules/server/default.nix` — sapphira, `modules/vds/default.nix` — otreca) читает их обёрткой `modules."3x-ui".reconfigRunner` (`podman exec 3xui_app python3 -c …`) и отдаёт скрипту `modules."3x-ui".reconfig` через `PANEL_BASE`/`PANEL_TOKEN`; токен не попадает ни в nix store, ни в журнал, ни в argv. Проверено 2026-11-16 на sapphira: без токена панель → 404, с чужим → 401, с верным → 200; `config.json` после `restartXrayService` **побайтово не изменился** (sha256 совпал) ⇒ ключи REALITY не меняются, клиентские ссылки не рвутся. **Юнит автоматический** (2026-11-16): `wantedBy = [ "podman-3xui_app.service" ]` → symlink `podman-3xui_app.service.wants/3xui-reconfig.service`, поэтому он стартует (а) при загрузке хоста и (б) при каждом старте/перезапуске контейнера панели; порядок — `after = [ "podman-3xui_app.service" "nginx.service" ]` (контейнер и nginx уже подняты; панель может слушать позже — обёртка ждёт готовности до 90 c и падает с внятным сообщением, загрузку не ломая). Ручной `systemctl start 3xui-reconfig.service` остаётся для сценария «панель показывает новое, сервер крутит старое»; он идемпотентен — повторный POST на свежем конфиге `config.json` не меняет. → R1.20.

20. **Домены флота живут в `lib/xlib/net.nix` (`domains.public/opencodes/internal/ad`), а не литералами.** Миграция на другой регистрируемый домен с сохранением субдоменов меняет `domains.public`; сервисные модули (`nginx`, `coredns`, `authelia`, `nextcloud`, `gitea`, `vds`, `opencode`) читают его через `fqdn`/`lan`. Литералы допустимы только в комментариях, `description`/`example`, email и trusted-key. **Домен панели 3x-ui — не в Nix, а в БД** (инвариант 19), поэтому его приводит юнит `3xui-domain-sync.service` (`modules/containers/3x-ui.nix`, скрипт — `modules."3x-ui".domainSync`): `before` + `wantedBy = podman-3xui_app.service`, идемпотентно правит `settings.webDomain` **до** старта контейнера и сам его не перезапускает. Миграция: `nixos-rebuild switch` → `systemctl restart podman-3xui_app` (см. ADR-0012, T63). DNS-провайдер, ACME и **AD-realm (`AD.ZEROQ.SU` — идентичность, не строка)** остаются вне репозитория.

## Ловушки (выглядит сломанным, намеренно)

| Где | Что выглядит ошибкой | На самом деле |
|---|---|---|
| `configurations/server.nix:129` | `firewall.enable = false` при 20 сервисах на `0.0.0.0` | Роутер фильтрует, см. инв. 3 |
| `configurations/mobile.nix:95`, `configurations/wsl.nix:59` | `stateVersion` 24.05 / 24.11 vs 26.05 | Каждый хост зафиксирован на своей версии |
| `modules/users.nix:66` | `uid = if hostname == "sapphira" then 1001 else …` | Костыль под 1000 = удалённый `yuyus`; удалять только после миграции ФС |
| `modules/containers/3x-ui.nix:113` | Раньше `image = …:latest` | **Запинено** на `v3.13.0` (инв. 5, ADR-0015; с 2026-12-23, до этого `v3.12.0`, `v3.11.0`, ещё раньше `v3.10.2`). `:latest` = тихий дрейф ядра; ядро — состояние панели, см. R1.8 |
| `modules/containers/3x-ui.nix:35` | `reality443Forwarding = true` на VDS | **Обязательно, НЕ удалять.** nginx stream (`vds/nginx.nix`) маршрутизирует `443 → 127.0.0.1:15380 → container:443`; без маппинга Xray REALITY мёртв. Удаление T10/C5 сломало — восстановлено `07a0437` |
| `vds/nginx.nix`, `events {}` | Пустой блок → `worker_connections` = **512** (дефолт) | Не баг, но и не запас: при окне недоступности REALITY клиенты дают ретрай-флуд и исчерпывают 512 → «не работает всё» даже после починки первопричины (1668 ошибок за ~40 мин). Известный пробел |
| Настройки панели | `GET https://pubray1.zeroq.su/` → **404** | Панель жива: `webBasePath=/pubray/`, реальный URL `https://pubray1.zeroq.su/pubray/`. Не «чинить» nginx под `/` |
| Панель 3x-ui на локальном адресе | `http://127.0.0.1:2049/pubray/...` → **403 с пустым телом**, `https://127.0.0.1:2049` → «SSL routines::wrong version number» | Не баг панели: она отвечает только на свой `webDomain` (`pubray1.zeroq.su` / `x.zeroq.su`) и говорит внутри контейнера по HTTP. Рабочий путь — публичный домен → инв. 19, R1.20 |
| `modules/server/default.nix:9-55` | Комментарий-блок выглядит как «список отключённых модулей» | T16 закрыла архив (`archive/server-modules/` — 12 файлов, `archive/containers/` — 3; `stirling-pdf.nix` удалён в `5dd7a58`), но **три импорта закомментированы сознательно**: `../containers/open-webui.nix:14`, `./glances.nix:29`, `./uptime-kuma.nix:55`. `open-webui.nix` **не активен** (выключен 2026-10-30: контейнер падал); glances/uptime-kuma — решение владельца. Строка «закомментированных импортов 0» была ложной, исправлено 2026-11-27 (ревью 2026-11-26) |
| `home/modules/opencode.nix:449` | `systemd.user.services.opencode-web.Service` | Правильный паттерн, не баг. Баг `serviceConfig` был и исправлен в `c73a698`. Ссылка «339/407» из более ранней редакции протухла дважды; актуальна строка 449. R2 удерживает от возврата |
| `home/modules/opencode.nix` | Конфиг opencode написан вручную (`xdg.configFile`), мимо `programs.opencode.settings` | HM-модуль `programs.opencode` — v1-only: ключ `plugin` (ед.ч.), `mcp` плоской картой, `tui.json` вместо `cli.json`, а `validateFiles.tui` требует `passthru.jsonschema.tui`, которого в v2-пакете нет. Писать руками — не «костыль», а требование v2 → R1.19 |
| `home/modules/opencode.nix` (sapphira) и `home/modules/opencode-desktop.nix` (rydiwo) | Два почти одинаковых модуля opencode — «дубль, который надо слить» | Осознанно: переработка рабочего opencode на сервере ломает агента владельца, а проверить её можно только чтением. Правка нового хоста не должна трогать старый → ADR-0009 |
| `~/.local/share/opencode/browser-control-extension/` на rydiwo | Расширение лежит на диске, а браузер его не видит | Расширение подгружается вручную в Chromium (unpacked, режим разработчика). MCP при этом запускается, но вкладками не управляет → ADR-0009 |
| `vetymae.webmux.zeroq.su` (nginx на sapphira) | Проксирует веб-терминал без всякой аутентификации в самом приложении | У webmux (`github.com/samoylenkodmitry/webmux`) **нет** auth: «кто достучался до порта — получил шелл твоим пользователем», а его README запрещает `0.0.0.0` и публичный интернет. Поэтому вход закрыт **Authelia forward-auth** (как на `tty.zeroq.su`) → ADR-0010 |
| `~/.omo/omo.jsonc` на sapphira | После удаления legacy-конфига из Nix на диске остаётся старый симлинк (dangling) | Legacy-конфиг `oh-my-openagent` (v2-несовместим) удалён из `home/modules/opencode.nix` 2026-10-25. Активен только `~/.config/opencode/oh-my-opencode-slim.json`. Остатки (`~/.omo/omo.jsonc`, `~/.config/opencode/oh-my-openagent.json`) снести вручную: `rm -f` → R1.19, ADR-0006 |
| `herdr integration install opencode` | Падает: `cannot update ~/.config/opencode/cli.json: config has multiple hard links` | `cli.json` — read-only симлинк в /nix/store, а herdr намеренно не пишет в файлы с несколькими хардлинками. Интеграция **не ставится сознательно**: на sapphira не установлена ни одна agent-интеграция herdr → R1.19 |
| `configurations/vds.nix:71-92` | `table inet filter` без финального правила/policy | Намеренно: политику задаёт `inet nixos-fw` (`policy drop`). `policy drop` в эту таблицу добавит второй финальный drop и заблокирует VDS целиком — см. инв. 6 |
| `100.64.0.0` | Первый адрес CGNAT `/10` | Tailscale-адрес sapphira, см. инв. 4 |
| `configurations/server.nix:79-81` | `z /mnt/services 0777` | World-writable корень данных всех сервисов. Права не «чинить» на месте: точка переносится с `/mnt/services` на `/var/lib/services` — T65 (решение владельца 2026-11-27) |
| `modules/server/samba.nix` (и `modules/vds/samba.nix`) | Шара `root` (`path=/`, `read only=no`, `force user=root`) и шары `oqyude`/`nixos` writable выглядят как дыра | **Принятый риск** (решение владельца 2026-11-27): доступ `oqyude` по SMB **не ограничивать** — `hosts allow`, read-only на `nixos` и сужение `valid users` не вводить. Шара `root` остаётся для универсального доступа. SMB-passdb свой (`tdbsam`, `unix password sync = No`), 445 роутером не проброшен. На otreca samba снята 2026-11-27 (импорт убран) — там она не нужна |

## Куда лезть по задаче

| Задача | Файл |
|---|---|
| Добавить хост | `configurations/default.nix` + `configurations/<host>.nix` + `configurations/{hardware,disko}/<host>.nix` |
| Добавить системный сервис | `modules/server/<name>.nix`, добавить в `modules/server/default.nix:imports` |
| Добавить home-пакет | `home/<device_type>.nix` |
| Добавить кросс-модульную опцию | `modules/options.nix` |
| Изменить mount/имя пользователя | `lib/xlib/dirs.nix`, `lib/xlib/device.nix` |
| Изменить домен / сертификат | `lib/xlib/net.nix` (`domains.public`) → `modules/server/coredns.nix` + `modules/server/nginx.nix` (или `vds/`); чеклист миграции — ADR-0012 |
| Sops-секрет | `secrets/<name>.<yaml\|json\|env\|ini>`; `modules/users.nix:99` подключает `secrets/default.yaml`; dotenv/json — через `mkUserSecret` |

## Проверки

```bash
# все outputs вычисляются (тяжело: 7 хостов; на sapphira уходит в swap)
nix flake check

# правки применились на целевой хост
nix build .#nixosConfigurations.<host>.config.system.build.toplevel

# CI (Gitea Actions) исполняется на самой sapphira, поэтому облегчён:
# `bash .ci/checks.sh --no-build` + eval `drvPath` только для sapphira. Прочие хосты
# проверяются вручную командой `nix build --dry-run` выше.

# форматирование и ShellCheck (devshell .#fmt — вывода `formatter` у флейка нет,
# см. ADR-0011: nix 2.34.9 роняет `nix flake check` на этом выводе)
nix develop .#fmt --command treefmt --fail-on-change .

# nixOnDroid — только на самом устройстве (или там, где есть aarch64 proot
# в store; на sapphira x86_64 его нет). Вывод — `build.activationPackage`,
# а не `system.build.toplevel` (в nix-on-droid такого нет), и нужен
# `--impure`: activation-script использует `builtins.storePath`. См. T64.
nix build --impure .#nixOnDroidConfigurations.epral.config.build.activationPackage

# внешний диск смонтирован (до рестарта сервисов на нём)
findmnt /home/oqyude/External
findmnt /mnt/services

# sops
sops --version
```

## Где НЕ лезть без ответа владельца

- `secrets/` (sops-encrypted, расшифровываются `/etc/ssh/id_ed25519` → циклический bootstrap).
- `let deploy` без проверки deploy-rs нод: `rydiwo` (ноутбук, может быть выключен).
- Любая правка, противоречащая «Подтверждённым инвариантам» выше.
- Ядро Xray 26.7.x → 26.9.x — миграция провалена, не повторять без отдельной задачи.

## Команды MetaAgent (on-demand)

- `/adr` — записать архитектурное решение
- `/red-team` — попытаться сломать дизайн
- `/risk-register` — зафиксировать допущения
- `/alt-arch` — описать альтернативу
- `/invariant-tests` — тесты-инварианты для ADR

## Жизненный цикл MetaAgent v3.0.0

```
INIT → ANALYSE → ROADMAP → [DESIGN] → DECOMPOSITION → EXECUTION → METASTATE → HANDOFF
```

Текущее состояние: см. `.agent/checkpoints.json` (`phases.init = completed`,
`phases.analyse = completed`, `phases.roadmap = completed`,
`phases.decomposition = completed`, `phases.execution = completed`,
`phases.metastate = completed`, `phases.handoff = in_progress`). High-severity
задач больше нет: T4 (mount-guard) и T20 (CI execute-bit) закрыты 2026-10-25.
Открытые задачи — non-high (T28–T31, T37, T58, T64–T66) и заблокированные
T47, T51, T53, T55, T56; в работе — T60, T61.
Список задач — только в `.agent/tasks/manifest.json`; `checkpoints.json` —
состояние сессии, не задач. Согласованность этой сводки с манифестом
проверяется автоматически: `.ci/tests/check-agent-consistency.py` (check #12).
