{
  config,
  lib,
  pkgs,
  inputs,
  xlib,
  ...
}:
# Standard reverse-proxy: HTTP/S termination upstream, backend on the LAN.
# x.zeroq.su is the 3x-ui controller panel — see 3x-ui.nix for the
# /subs/, /subsjs/, /clash/ routing logic.
let
  # Upstream host for the `sites` list below — the LAN address of the home
  # server, from the fleet registry (lib/xlib/net.nix).
  server = xlib.net.hosts.sapphira.lan;

  # DNS names come from the fleet registry (lib/xlib/net.nix): a move to
  # another registrable domain changes `domains.public` there, not this file.
  fqdn = name: "${name}.${xlib.net.domains.public}";
  opencodes = name: "${name}.${xlib.net.domains.opencodes}";

  mkProxy =
    {
      domain,
      port,
      addSSL ? false,
      extraConfig ? "",
    }:
    {
      name = domain;
      value = {
        enableACME = true;
        locations."/" = {
          proxyPass = "http://${server}:${toString port}";
          proxyWebsockets = true;
        };
      }
      // lib.optionalAttrs (!addSSL) { forceSSL = true; }
      // lib.optionalAttrs addSSL { addSSL = true; }
      // lib.optionalAttrs (extraConfig != "") { inherit extraConfig; };
    };

  bigUploads = "client_max_body_size 5G;";

  sites = [
    {
      domain = fqdn "immich";
      port = 2283;
      addSSL = true;
      extraConfig = bigUploads;
    }
    # 2026-10-30: kuma.zeroq.su убран вместе с модулем uptime-kuma
    # (падал по таймауту). Иначе vhost проксирует в мёртвый upstream и отдаёт 502.
    # {
    #   domain = "kuma.zeroq.su";
    #   port = 4001;
    # }
    # 2026-10-30: health.zeroq.su убран — проксировал на 127.0.0.1:19999 (netdata),
    # а netdata в этой системе не установлен вообще: ни юнита, ни процесса,
    # только 1.5 ГБ мусора в /var/cache/netdata. Живой проверкой: из 19 локальных
    # портов, на которые ссылается nginx, этот единственный не отвечает.
    # Вернуть вместе с модулем netdata.
    # {
    #   domain = "health.zeroq.su";
    #   port = 19999;
    # }
    {
      domain = fqdn "git";
      port = 3000;
    }
    {
      domain = fqdn "homebox";
      port = 7745;
    }
    {
      domain = fqdn "flux";
      port = 6061;
    }
    {
      domain = fqdn "tape-rotation";
      port = 5174;
    }
    # NOTE: open.zeroq.su is intentionally NOT in this `sites` list —
    # mkProxy hard-codes ${server} = 192.168.1.20, but the Open WebUI
    # container binds to 127.0.0.1:8080 only (loopback, see
    # modules/containers/open-webui.nix). The vhost is added directly
    # to `virtualHosts` below, alongside x.zeroq.su (3x-ui panel,
    # same loopback-only pattern).
    {
      domain = fqdn "navidrome";
      port = 4533;
      addSSL = true;
    }
    {
      domain = fqdn "calibre";
      port = 8083;
      extraConfig = bigUploads;
    }
    {
      domain = fqdn "nix-cache";
      port = 5000;
      extraConfig = bigUploads;
    }
    {
      domain = fqdn "pdf";
      port = 8446;
      extraConfig = bigUploads;
    }
  ];
in
{
  services.nginx = {
    enable = true;
    # Пакет nginx задан общим модулем modules/nginx-mainline.nix
    # (CVE-2026-123007: 1.31.9 из master, пока фикс не доехал до unstable).
    recommendedGzipSettings = true;
    recommendedOptimisation = true;
    recommendedProxySettings = true;
    recommendedTlsSettings = true;

    # nextcloud.private слушает и tailscale-адрес (100.64.0.0:10000), а tailscaled
    # назначает его асинхронно (и перезапускается в том же switch). Без ожидания
    # nginx-pre-start падает с bind(99: Cannot assign requested address): nginx
    # лежит ~60 с при загрузке, а switch-to-configuration выходит с exit 4
    # «Failed to restart nginx.service». Ждём адрес на tailscale0 (до 30 с);
    # порядок относительно tailscaled.service задан в systemd.services.nginx ниже.
    preStart = ''
      i=0
      while ! ${pkgs.iproute2}/bin/ip -4 -o addr show dev tailscale0 2>/dev/null \
        | grep -q "inet "; do
        i=$((i + 1))
        [ "$i" -ge 30 ] && break
        sleep 1
      done
    '';
    # gixy 0.13.1 (Gixy-Next, nixpkgs cdaea047fcab) добавил два Medium-плагина,
    # из-за которых падает сборка nginx.conf (checkConfig):
    #  * proxy_pass_normalized — regex-location'ы vhost'а onlyoffice
    #    (`proxy_pass http://onlyoffice-docservice$2$is_args$args` и т.п.)
    #    из upstream NixOS-модуля services.onlyoffice, не наш код;
    #  * proxy_set_header_redefinition — вложенные proxy_set_header в
    #    internal-локациях `= /authelia` (forward-auth) и в vhost'е
    #    onlyoffice заменяют http-уровень recommendedProxySettings
    #    (Host/X-Real-IP/X-Forwarded-Server) — поведение как раньше.
    # Оба — стилевые предупреждения, конфиг валиден (nginx -t + живой хост).
    # Снять, когда upstream поправит onlyoffice-модуль / gixy-плагин.
    # ВАЖНО: дефолтный список skips (default_server_flag, try_files_is_evil_too,
    # proxy_buffering_off, ssl_ecdh_curve) перечислен заново — объявление
    # опции заменяет default, а не дополняет его.
    checkConfig.skips = [
      "default_server_flag"
      "try_files_is_evil_too"
      "proxy_buffering_off"
      "ssl_ecdh_curve"
      "proxy_pass_normalized"
      "proxy_set_header_redefinition"
    ];
    virtualHosts = (builtins.listToAttrs (map mkProxy sites)) // {
      "nextcloud.private" = {
        forceSSL = false;
        enableACME = false;
        listen = [
          {
            addr = xlib.net.hosts.sapphira.tailscale;
            port = 10000;
          }
          {
            addr = xlib.net.hosts.sapphira.lan;
            port = 10000;
          }
          {
            addr = "127.0.0.1";
            port = 10000;
          }
        ];
      };
      "${fqdn "office"}" = {
        forceSSL = true;
        enableACME = true;
      };
      # tty.zeroq.su — web-shell (ttyd) behind Authelia forward-auth.
      # ttyd listens on 127.0.0.1:7681 only (modules/server/ttyd.nix), so
      # nginx is the only ingress. Same auth_request / 401→302 wiring as
      # vtimeline.zeroq.su above — the wildcard rule `*.zeroq.su` in
      # modules/server/authelia.nix already covers this subdomain under
      # `one_factor`, so no policy change is needed.
      "${fqdn "tty"}" = {
        forceSSL = true;
        enableACME = true;
        locations = {
          "/" = {
            proxyPass = "http://127.0.0.1:7681";
            proxyWebsockets = true;
            extraConfig = ''
              auth_request /authelia;
              auth_request_set $authelia_user $upstream_http_remote_user;
              # Same 401→302 trick as vtimeline.zeroq.su: a bare 302 from
              # Authelia surfaces to the client as a 500 ("auth request
              # unexpected status"), so we rewrite the response status to
              # a 302 pointing at the authelia login UI with an absolute
              # `$scheme://$host$request_uri` so the post-login `rd`
              # lands the user back on tty.zeroq.su, not on
              # authelia.zeroq.su/<path>.
              error_page 401 =302 https://${fqdn "authelia"}/?rd=$scheme://$host$request_uri;
            '';
          };
          "= /authelia" = {
            extraConfig = ''
              internal;
              proxy_pass http://127.0.0.1:${toString xlib.net.ports.authelia}/api/authz/forward-auth;
              # Never forward the client request body to the auth
              # subrequest. nginx relays the original Content-Length to
              # /authelia but does not relay the body itself, so Authelia
              # blocks waiting for bytes that never arrive and finally
              # answers 408 — a status `auth_request` cannot classify, so
              # nginx reports it to the client as 500 + an HTML error
              # page. Every bodied POST (JSON upload, zip ingest) died
              # this way while plain GETs worked, which is why the page
              # loaded fine but uploads failed with "Server returned
              # non-JSON". Clearing the body and Content-Length makes
              # Authelia authorise on the forwarded headers alone, which
              # is all forward-auth needs. Verified on a reproduction
              # bench: bodied POSTs went 500 (HTML, 6 s timeout) -> 201
              # (JSON, ~10 ms).
              proxy_pass_request_body off;
              proxy_set_header Content-Length "";
              proxy_set_header X-Original-URL $request_uri;
              proxy_set_header X-Forwarded-Proto $scheme;
              proxy_set_header X-Forwarded-Host $host;
              proxy_set_header X-Forwarded-Method $request_method;
              proxy_set_header X-Forwarded-Uri $request_uri;
              proxy_set_header X-Forwarded-For $remote_addr;
              # Same Accept-forces-401 trick as vtimeline.zeroq.su — see
              # the comment there for why Authelia's default 302 is
              # harmful here.
              proxy_set_header Accept "application/json";
            '';
          };
        };
      };
      # vetymae.webmux.zeroq.su — webmux (github.com/samoylenkodmitry/webmux):
      # веб-терминал к tmux-сессиям на vetymae (Windows 11, 192.168.1.100).
      # На хосте поднято scheduled task'ом "WebmuxServe" (run-service.ps1:
      # HOST=0.0.0.0, PORT=8083, TMUX_BIN=psmux), слушает 0.0.0.0:8083.
      #
      # Upstream — LAN-адрес vetymae (192.168.1.100), а не tailscale
      # 100.86.62.4: tailscaled на vetymae застрял в NoState с обнулённым
      # PrivateNodeKey — узел виден в tailnet, но не принимает ни одного
      # пакета (тот же аргумент, что у vetymae.opencodes.zeroq.su выше).
      #
      # БЕЗ Authelia это был бы ПУБЛИЧНЫЙ ШЕЛЛ: у webmux нет своей
      # аутентификации («кто достучался до порта — получил шелл твоим
      # пользователем»), а его README прямо запрещает 0.0.0.0 и публичный
      # интернет. Поэтому вход — Authelia forward-auth, ровно как на
      # tty.zeroq.su (ttyd — тоже веб-терминал). Wildcard `*.zeroq.su` в
      # access_control покрывает домен, правки политики не нужны.
      #
      # proxyWebsockets обязателен: терминал стримится по WS
      # (/ws/session/<name>), без апгрейда вкладка не получит ни байта.
      "${fqdn "vetymae.webmux"}" = {
        forceSSL = true;
        enableACME = true;
        locations = {
          "/" = {
            proxyPass = "http://${xlib.net.hosts.vetymae.lan}:8083";
            proxyWebsockets = true;
            extraConfig = ''
              auth_request /authelia;
              auth_request_set $authelia_user $upstream_http_remote_user;
              # Тот же 401→302-трюк, что на tty.zeroq.su и vtimeline.zeroq.su:
              # auth_request считает только 2xx/4xx, а Authelia на анонимном
              # запросе отдаёт 302 + Location → nginx показал бы 500 «auth
              # request unexpected status». Редирект ведёт на логин с
              # абсолютным rd, чтобы после входа вернуться именно сюда.
              error_page 401 =302 https://${fqdn "authelia"}/?rd=$scheme://$host$request_uri;
              # Долгоживущие WS-соединения терминала: дефолтные 60 с
              # read/send-timeout рвут простаивающую вкладку.
              proxy_read_timeout 3600s;
              proxy_send_timeout 3600s;
            '';
          };
          "= /authelia" = {
            extraConfig = ''
              internal;
              proxy_pass http://127.0.0.1:${toString xlib.net.ports.authelia}/api/authz/forward-auth;
              # Тело запроса в subrequest не отправляем: Authelia решает по
              # заголовкам, а без этого он ждёт байты, которых не будет, и
              # отвечает 408 — статус, который auth_request не классифицирует
              # (подробный комментарий у vtimeline.zeroq.su).
              proxy_pass_request_body off;
              proxy_set_header Content-Length "";
              proxy_set_header X-Original-URL $request_uri;
              proxy_set_header X-Forwarded-Proto $scheme;
              proxy_set_header X-Forwarded-Host $host;
              proxy_set_header X-Forwarded-Method $request_method;
              proxy_set_header X-Forwarded-Uri $request_uri;
              proxy_set_header X-Forwarded-For $remote_addr;
              # Форсируем 401 вместо 302 + Location — см. комментарий выше.
              proxy_set_header Accept "application/json";
            '';
          };
        };
      };
      # engipy.zeroq.su — FastAPI + SBERT webapp (подбор ГЭСН по ВОР).
      #
      # Vhost был вынесен в modules/server/engipy-frontend.nix
      # (sapphira-стиль, см. комментарий там). nginx-only изменения,
      # включая Authelia forward-auth и static SPA-fallback, живут
      # в том модуле и активируются через host.engipy-frontend.enable.
      # Authelia login UI — same podman container on 127.0.0.1:9091 as the
      # forward-auth endpoint above, just exposed on a separate vhost so
      # Authelia has a stable absolute URL to redirect users to. Authelia
      # generates internal links against $session.cookies[0].authelia_url,
      # which is set to https://${autheliaFqdn}/ in modules/server/authelia.nix.
      "${fqdn "authelia"}" = {
        forceSSL = true;
        enableACME = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString xlib.net.ports.authelia}";
          proxyWebsockets = true;
        };
      };
      "pdf.private" = {
        forceSSL = false;
        enableACME = false;
        # Слушателя на 0.0.0.0:80 здесь больше нет (решение владельца
        # 2026-12-03): «голый IP» был единственным, что он давал. Доступ
        # остаётся по LAN/Tailscale/localhost на 8446 и через vhost
        # pdf.zeroq.su (fqdn "pdf" → тот же 8446, см. hosts выше).
        listen = [
          {
            addr = xlib.net.hosts.sapphira.tailscale;
            port = 8446;
          }
          {
            addr = xlib.net.hosts.sapphira.lan;
            port = 8446;
          }
          {
            addr = "127.0.0.1";
            port = 8446;
          }
        ];
        extraConfig = bigUploads;
      };
      "${fqdn "x"}" = {
        forceSSL = true;
        enableACME = true;
        locations = {
          "/" = {
            proxyPass = "http://127.0.0.1:2049";
            proxyWebsockets = true;
          };
          "/subs/" = {
            proxyPass = "http://127.0.0.1:2096";
            proxyWebsockets = true;
          };
          "/subsjs/" = {
            proxyPass = "http://127.0.0.1:2096";
            proxyWebsockets = true;
          };
          "/clash/" = {
            proxyPass = "http://127.0.0.1:2096";
            proxyWebsockets = true;
          };
        };
      };
      # Open WebUI — same loopback-only pattern as x.zeroq.su above.
      # The container listens on 127.0.0.1:8080 (modules/containers/open-webui.nix),
      # so we proxy_pass to 127.0.0.1, not the LAN IP. The two extra
      # directives are required by the upstream HTTPS docs:
      # proxy_buffering off for SSE streaming (markdown in chat breaks
      # under the default `proxy_buffering on` from recommendedProxySettings),
      # and a 300 s read timeout for long LLM completions.
      # 2026-10-30: open.zeroq.su убран вместе с контейнером open-webui
      # (образ 4.69 ГБ, контейнер падал). Вернуть вместе с импортом
      # ../containers/open-webui.nix в modules/server/default.nix.
      # "open.zeroq.su" = {
      #   forceSSL = true;
      #   enableACME = true;
      #   locations."/" = {
      #     proxyPass = "http://127.0.0.1:8080";
      #     proxyWebsockets = true;
      #   };
      #   extraConfig = ''
      #     proxy_buffering off;
      #     proxy_read_timeout 300s;
      #   '';
      # };
      "${xlib.net.domains.public}" = {
        forceSSL = true;
        enableACME = true;
        root = pkgs.writeTextDir "index.html" ''
          <!doctype html>
          <html>
          <body>
            <pre>What are you doing here?</pre>
          </body>
          </html>
        '';
        locations."/guest/" = {
          # pdf.private больше не слушает порт 80 (см. vhost выше): апстрим —
          # тот же vhost на 127.0.0.1:8446.
          proxyPass = "http://127.0.0.1:8446";
          proxyWebsockets = true;
        };
      };
      # vetymae (Windows 11, 192.168.1.100) — opencode web, запускается
      # алиасом `oc-serve` из Windows ~/.bashrc (`opencode serve --hostname
      # 0.0.0.0 --port 4096`). Аутентификация включена через
      # OPENCODE_SERVER_PASSWORD из того же .bashrc, поэтому апстрим отвечает
      # 401 без пароля — это ожидаемо, не поломка.
      #
      # Upstream указывает на LAN, а не на 100.86.62.4 (Tailscale), потому
      # что tailscaled на vetymae застрял в NoState с обнулённым
      # PrivateNodeKey: узел виден в tailnet как online, но не принимает
      # ни одного пакета (проверено с двух узлов — sapphira и otreca —
      # и по 22, и по 4096). Рестарт службы Tailscale не помогает, нужен
      # интерактивный `tailscale up` на самом хосте. Вернуться на tailnet
      # стоит только после этого.
      "${opencodes "vetymae"}" = {
        forceSSL = true;
        enableACME = true;
        locations."/" = {
          proxyPass = "http://${xlib.net.hosts.vetymae.lan}:${toString xlib.net.ports.opencode}";
          proxyWebsockets = true;
        };
      };
      "${opencodes "lamet"}" = {
        forceSSL = true;
        enableACME = true;
        locations."/" = {
          proxyPass = "http://${xlib.net.hosts.lamet.tailscale}:${toString xlib.net.ports.opencode}";
          proxyWebsockets = true;
        };
      };
      # etherea (Windows, tailscale 100.125.228.63) — opencode v2 в
      # service-режиме: `opencode serve --service` (PID 16596), читает
      # ~/.config/opencode/service.json → hostname 0.0.0.0, port 4096,
      # username/password (OPENCODE_SERVER_USERNAME/PASSWORD). Апстрим
      # отдаёт web-UI и API на 4096.
      #
      # Upstream — tailscale-адрес, а не LAN: etherea подключён к tailnet
      # (nmilocerdova49@), и LAN-адрес хоста не зафиксирован/не известен
      # из реестра. Tailscale-адрес стабилен.
      #
      # DNS: *.opencodes.zeroq.su — wildcard CNAME на home.zeroq.su
      # (37.128.246.126), поэтому поддомен etherea.opencodes.zeroq.su
      # резолвится без правки zone.
      #
      # В service.json у etherea в `cors` прописан
      # https://prplx-pc.opencodes.zeroq.su — это отдельное имя для
      # этой же машины. CORS применяется только к cross-origin запросам;
      # веб-UI, отданный через этот же nginx-vhost, идёт same-origin,
      # поэтому расхождение имён на работу не влияет.
      "${opencodes "etherea"}" = {
        forceSSL = true;
        enableACME = true;
        locations."/" = {
          proxyPass = "http://${xlib.net.hosts.etherea.tailscale}:${toString xlib.net.ports.opencode}";
          proxyWebsockets = true;
        };
      };
      # dejavu (Windows, tailscale 100.86.134.111) — по образцу lamet.
      # ВАЖНО: на момент правки (2026-11-05) узел dejavu ОФФЛАЙН —
      # tailscale status: "offline, last seen 8h ago"; ssh по 22 и ICMP
      # не проходят. Апстрим 100.86.134.111:4096 не проверен, потому
      # что хост недоступен. Vhost поднимается вместе с etherea, и
      # отдаёт 502, пока dejavu не поднимут и не запустят на нём
      # opencode на 4096. Это ожидаемо, а не поломка конфига.
      "${opencodes "dejavu"}" = {
        forceSSL = true;
        enableACME = true;
        locations."/" = {
          proxyPass = "http://${xlib.net.hosts.dejavu.tailscale}:${toString xlib.net.ports.opencode}";
          proxyWebsockets = true;
        };
      };
      # rydiwo (Chuwi MiniBook, device: secondary) — opencode v2 как
      # systemd user service на 0.0.0.0:4096 (home/modules/opencode-desktop.nix).
      # Это desktop-адаптация: тот же плагин oh-my-opencode-slim@3.0.5 и тот
      # же конфиг, что на vetymae, плюс browser-control MCP (видимый браузер).
      #
      # Upstream — tailscale-адрес 100.92.238.19, а НЕ LAN 192.168.1.102:
      # LAN-адрес rydiwo — DHCP-lease, и он уже один раз уезжал на другую
      # машину (LAMET, см. ~/.ssh/config на vetymae). Tailscale-адрес стабилен;
      # проверено с sapphira 2026-11-06: `tailscale ping 100.92.238.19` →
      # direct, 26 ms.
      #
      # DNS: *.opencodes.zeroq.su — wildcard CNAME на home.zeroq.su
      # (37.128.246.126), отдельная запись в zone не нужна.
      "${opencodes "rydiwo"}" = {
        forceSSL = true;
        enableACME = true;
        locations."/" = {
          proxyPass = "http://${xlib.net.hosts.rydiwo.tailscale}:${toString xlib.net.ports.opencode}";
          proxyWebsockets = true;
        };
      };
      # sapphira itself: opencode web runs as a systemd user service
      # (programs.opencode.web.enable in home/modules/opencode.nix) on
      # 127.0.0.1:4096 with --hostname 0.0.0.0.
      "${fqdn "opencode"}" = {
        forceSSL = true;
        enableACME = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString xlib.net.ports.opencode}";
          proxyWebsockets = true;
        };
      };
      "${fqdn "nextcloud"}" = {
        forceSSL = true;
        enableACME = true;
        locations = {
          "/" = {
            proxyPass = "http://${server}:10000";
            proxyWebsockets = true;
          };
          "/whiteboard" = {
            proxyPass = "http://${server}:3002";
            proxyWebsockets = true;
          };
        };
        extraConfig = bigUploads;
      };
    };
  };
  systemd.services.nginx = {
    after = [ "tailscaled.service" ];
    wants = [ "tailscaled.service" ];
  };
  # networking.firewall is intentionally unused on sapphira (R1.3):
  # the network boundary is the router, not the host firewall.

  # Note: the previous vtimeline-htpasswd sops declaration lived here. It
  # was removed when authelia replaced nginx's auth_basic (see the vtimeline
  # vhost above). The encrypted file modules/server/secrets/vtimeline-htpasswd.yaml
  # itself was kept untouched per the repo policy of not modifying secrets
  # without explicit owner sign-off; delete it with `sops --version` and
  # `rm` once the cutover is verified.
}
