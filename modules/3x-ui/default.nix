{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules."3x-ui";
  # Имя контейнера панели 3x-ui (modules/containers/3x-ui.nix:59).
  panelContainer = "3xui_app";
  # Путь к БД панели ВНУТРИ контейнера: bind-mount
  # `${services-nodes}/<host>/3x-ui/db` → `/etc/x-ui`
  # (modules/containers/3x-ui.nix:85). Внутри контейнера путь одинаков на
  # otreca и sapphira, поэтому пакет обёртки не зависит от хоста.
  panelDbUri = "file:/etc/x-ui/x-ui.db?mode=ro";
  # Читает значение одной настройки панели из таблицы `settings`.
  # Печатает ТОЛЬКО значение (пустую строку, если настройки нет): токен
  # не должен утекать ни в stderr, ни в argv, ни в журнал.
  readSettingPy = ''
    import sqlite3, sys
    con = sqlite3.connect(sys.argv[1], uri=True)
    row = con.execute("select value from settings where key = ?", (sys.argv[2],)).fetchone()
    sys.stdout.write((row[0] if row and row[0] else "") + "\n")
  '';
  # Записывает значение одной настройки в таблицу `settings` (открывает БД
  # на запись). Используется только `domainSync`, который запускается ДО
  # контейнера панели — конкурентного доступа к SQLite в этот момент нет.
  writeSettingPy = ''
    import sqlite3, sys
    con = sqlite3.connect(sys.argv[1], timeout=10)
    con.execute("PRAGMA busy_timeout = 10000")
    cur = con.execute(
        "update settings set value = ? where key = ?",
        (sys.argv[3], sys.argv[2]),
    )
    if cur.rowcount == 0:
        con.execute(
            "insert into settings(key, value) values(?, ?)",
            (sys.argv[2], sys.argv[3]),
        )
    con.commit()
    con.close()
  '';
in
{
  options.modules."3x-ui" = {
    reconfig = lib.mkOption {
      type = lib.types.package;
      description = "Скрипт `reconfig`, который POST'ит /panel/api/server/restartXrayService в локальный apiToken панели. Записывает `config.json` из БД и рестартит xray. Значения `PANEL_BASE`/`PANEL_TOKEN` приходят из обёртки `reconfigRunner`. R1.18 (.agent/rules/project-rules.md).";
      default = pkgs.writeShellApplication {
        name = "reconfig";
        # grep нужен для проверки ответа панели; он берётся из own runtimeInputs,
        # а не из PATH окружения юнита — иначе скрипт падает с
        # «grep: command not found».
        runtimeInputs = [
          pkgs.curl
          pkgs.gnugrep
        ];
        text = ''
          #!/usr/bin/env bash
          # Перегенерировать config.json на 3x-ui-ноде и рестартнуть xray.
          #
          # Проблема, которую лечит этот скрипт (R1.18, 2026-10-21):
          #   правка REALITY-инбаунда в UI панели меняет БД, но
          #   config.json НЕ переписывается — панель пишет его только
          #   при старте контейнера и через POST /server/restartXrayService.
          #   Сервер продолжает крутить старый файл -> ссылки у клиентов
          #   ломаются молча. Этот скрипт дёргает нужный эндпоинт.
          #
          # Использование (обычно вызывается обёрткой `reconfigRunner`,
          # которая берёт PANEL_BASE/PANEL_TOKEN из БД панели):
          #   PANEL_URL=https://pubray1.zeroq.su \
          #   PANEL_BASE=/pubray PANEL_TOKEN=<api_token> \
          #     reconfig
          set -euo pipefail

          : "''${PANEL_URL:?PANEL_URL is required (e.g. https://pubray1.zeroq.su or https://x.zeroq.su)}"
          : "''${PANEL_BASE:=/}"
          : "''${PANEL_TOKEN:?PANEL_TOKEN is required}"

          BASE="''${PANEL_BASE%/}"
          URL="''${PANEL_URL%/}''${BASE}/panel/api/server/restartXrayService"

          # Токен нельзя класть в argv: `ps` показывает чужие процессы
          # всем локальным пользователям. Заголовок уходит в curl через
          # stdin (`--config -`), поэтому в списке процессов его нет.
          # В config-файле curl кавычки и обратный слэш экранируются,
          # поэтому токен вне безопасного набора не поддерживается —
          # проверяем заранее и падаем внятно.
          if [[ "$PANEL_TOKEN" =~ [^A-Za-z0-9._~+/=-] ]]; then
              echo "[reconfig] ERROR: PANEL_TOKEN contains characters unsupported by the curl config transport" >&2
              exit 1
          fi

          echo "[reconfig] POST $URL" >&2
          RESPONSE="$(printf 'header = "Authorization: Bearer %s"\n' "$PANEL_TOKEN" \
            | curl -sS --max-time 60 -k --config - -X POST "$URL")"

          if ! printf '%s' "$RESPONSE" | grep -q '"success":true'; then
              echo "[reconfig] ERROR: $RESPONSE" >&2
              exit 1
          fi

          echo "[reconfig] OK: xray regenerated and restarted" >&2
          printf '%s\n' "$RESPONSE"
        '';
      };
      defaultText = lib.literalExpression "writeShellApplication { name = \"reconfig\"; }";
    };

    reconfigRunner = lib.mkOption {
      type = lib.types.package;
      description = "Обёртка юнита `3xui-reconfig`: читает `webBasePath` и `apiToken` из БД панели 3x-ui в рантайме и передаёт их скрипту `reconfig` через PANEL_BASE/PANEL_TOKEN. Секретов в nix store нет, в журнал токен не пишется (только длина). R1.18.";
      default = pkgs.writeShellApplication {
        name = "reconfig-runner";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.podman
        ];
        text = ''
          # Обёртка юнита 3xui-reconfig: достаёт из БД панели 3x-ui значения
          # `webBasePath` и `apiToken` и передаёт их скрипту `reconfig` через
          # переменные окружения PANEL_BASE / PANEL_TOKEN.
          #
          # Почему так (2026-11-16):
          #   * в юнитах стояли ЛИТЕРАЛЫ «PANEL_BASE=@base» и
          #     «PANEL_TOKEN=@api_token», которые никто не подставлял: curl
          #     уходил на «https://pubray1.zeroq.su@base/panel/api/...» и
          #     падал с «curl: (6) Could not resolve host: base».
          #     Юнит не работал НИКОГДА — ни на otreca, ни на sapphira;
          #   * webBasePath и apiToken — это СОСТОЯНИЕ панели (таблица
          #     `settings` БД), а не константы: база веб-панели может
          #     смениться, токен ротируется.
          #
          # Токен живёт только в рантайме: в nix store его нет, в журнал
          # не пишется (в журнал уходит только длина), в argv не попадает.
          #
          # Юнит автозапускается (а) при загрузке хоста и (б) при каждом
          # старте контейнера панели — поэтому к моменту POST панель может
          # ещё не слушать: ждём готовности (PANEL_WAIT_SECONDS, по умолчанию
          # 90 c) и только потом шлём запрос.

          CONTAINER="${panelContainer}"
          DB_URI="${panelDbUri}"

          log() {
              printf '[reconfig] %s\n' "$*" >&2
          }

          : "''${PANEL_URL:?PANEL_URL is required (e.g. https://pubray1.zeroq.su or https://x.zeroq.su)}"

          if ! podman container exists "$CONTAINER" >/dev/null 2>&1; then
              log "ERROR: container '$CONTAINER' not found — the 3x-ui panel is not running, or it is not visible to this podman instance (podman ps -a)"
              exit 1
          fi

          PANEL_BASE="$(
              podman exec "$CONTAINER" python3 -c '${readSettingPy}' "$DB_URI" webBasePath
          )" || {
              log "ERROR: cannot read webBasePath from the panel database ($CONTAINER:$DB_URI)"
              exit 1
          }

          PANEL_TOKEN="$(
              podman exec "$CONTAINER" python3 -c '${readSettingPy}' "$DB_URI" apiToken
          )" || {
              log "ERROR: cannot read apiToken from the panel database ($CONTAINER:$DB_URI)"
              exit 1
          }

          if [ -z "$PANEL_TOKEN" ]; then
              log "ERROR: apiToken is empty in the settings table of the panel database ($CONTAINER)"
              exit 1
          fi

          TOKEN_LEN=''${#PANEL_TOKEN}
          log "panel database: webBasePath='$PANEL_BASE' apiToken received ($TOKEN_LEN chars)"

          # Ждём, пока панель начнёт отвечать. При автозапуске контейнер панели
          # и nginx поднимаются параллельно, а HTTP-сервер панели может
          # начать слушать не сразу. Проба — GET без токена: любой HTTP-ответ
          # (404/401) значит «сервер панели жив», 000 — не отвечает.
          BASE="''${PANEL_BASE%/}"
          PROBE_URL="''${PANEL_URL%/}''${BASE}/panel/api/server/restartXrayService"
          WAIT_SECONDS="''${PANEL_WAIT_SECONDS:-90}"
          deadline=$(( SECONDS + WAIT_SECONDS ))
          while :; do
              code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "$PROBE_URL" 2>/dev/null)" || code="000"
              if [ "$code" != "000" ]; then
                  break
              fi
              if [ "$SECONDS" -ge "$deadline" ]; then
                  log "ERROR: the panel does not answer at $PROBE_URL after ''${WAIT_SECONDS}s — xray was NOT restarted"
                  exit 1
              fi
              log "waiting for the panel at $PROBE_URL ..."
              sleep 3
          done

          export PANEL_BASE PANEL_TOKEN
          exec ${lib.getExe cfg.reconfig}
        '';
      };
      defaultText = lib.literalExpression "writeShellApplication { name = \"reconfig-runner\"; }";
    };

    domainSync = lib.mkOption {
      type = lib.types.package;
      description = ''
        Скрипт `3xui-domain-sync`: приводит `webDomain` в таблице `settings`
        БД панели 3x-ui к домену, объявленному в Nix. Панель читает
        `webDomain` при старте и отвечает только на него (403 на чужой Host —
        R1.20/инвариант 19), поэтому юнит `3xui-domain-sync` запускается
        ДО контейнера (`before` + `wantedBy = podman-3xui_app.service`, см.
        modules/containers/3x-ui.nix). Идемпотентен: при совпадении ничего
        не пишет. Если БД ещё нет (первый запуск) — выходит без ошибки.
      '';
      default = pkgs.writeShellApplication {
        name = "3xui-domain-sync";
        runtimeInputs = [ pkgs.python3 ];
        text = ''
          #!/usr/bin/env bash
          # Сверка persisted-домена панели 3x-ui с Nix.
          #
          # Зачем: `webDomain` живёт в БД панели, а не в Nix (инвариант 19).
          # При миграции на другой домен `nixos-rebuild` обновляет nginx и
          # сертификаты, но панель продолжает отвечать на старое имя и
          # отдаёт 403 на новый Host. Этот юнит выполняется до старта
          # контейнера и правит БД, пока панель ещё не запущена.
          #
          # Миграция: nixos-rebuild switch → systemctl restart podman-3xui_app.
          # (Юнит не перезапускает контейнер сам: иначе получился бы цикл
          # зависимостей.)
          set -euo pipefail

          : "''${PANEL_DB:?PANEL_DB is required (host path to x-ui.db)}"
          : "''${PANEL_DOMAIN:?PANEL_DOMAIN is required (webDomain declared in Nix)}"

          log() { printf '[domain-sync] %s\n' "$*" >&2; }

          if [ ! -f "$PANEL_DB" ]; then
              log "database not found at '$PANEL_DB' — nothing to reconcile (first boot?)"
              exit 0
          fi

          DB_URI="file:''${PANEL_DB}?mode=ro"
          CURRENT="$(python3 -c '${readSettingPy}' "$DB_URI" webDomain)"

          if [ "$CURRENT" = "$PANEL_DOMAIN" ]; then
              log "webDomain is already '$PANEL_DOMAIN' — no change"
              exit 0
          fi

          log "webDomain '$CURRENT' -> '$PANEL_DOMAIN'"
          python3 -c '${writeSettingPy}' "$PANEL_DB" webDomain "$PANEL_DOMAIN"
          log "database updated; the panel reads webDomain when the container starts"
        '';
      };
      defaultText = lib.literalExpression "writeShellApplication { name = \"3xui-domain-sync\"; }";
    };
  };
}
