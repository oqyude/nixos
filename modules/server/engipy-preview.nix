# engipy-preview — nginx vhost на sapphira, который ЦЕЛИКОМ проксирует
# `engipy-preview.zeroq.su` на выделенную машину (Ubuntu + nginx + uvicorn),
# с той же forward-auth Authelia, что у `engipy.zeroq.su`.
#
# Зачем отдельный модуль, а не `host.engipy-frontend`: там nginx на sapphira
# ОТДАЁТ СТАТИКУ из /var/lib/engipy/web и проксирует только `/api/*` на rydiwo.
# Здесь наоборот: весь сайт живёт на другой машине, sapphira не знает ни про
# /var/www, ни про порт 8000, и не должна.
#
# Защита — тот же механизм, что у остальных vhost'ов под *.zeroq.su: суб-запрос
# `auth_request /authelia` к Authelia на 127.0.0.1:9091. Правило доступа уже
# покрывает `*.zeroq.su` (policy one_factor) в modules/server/authelia.nix —
# отдельная запись под новый домен НЕ нужна.
{ config, lib, xlib, ... }:
let
  cfg = config.host.engipy-preview;
  fqdn = name: "${name}.${xlib.net.domains.public}";
in
{
  options.host.engipy-preview = {
    enable = lib.mkEnableOption ''
      engipy preview: добавить vhost engipy-preview.zeroq.su, который целиком
      проксирует запросы на выделенную машину (там свой nginx + uvicorn).
      Пользователь видит домен preview, Authelia проверяет его так же, как
      остальные vhost'ы под *.zeroq.su.
    '';

    domain = lib.mkOption {
      type = lib.types.str;
      default = fqdn "engipy-preview";
      description = "Публичный домен vhost'а на sapphira.";
    };

    upstream = lib.mkOption {
      type = lib.types.str;
      default = "89.169.145.120";
      example = "89.169.145.120";
      description = ''
        Адрес машины, где развёрнут сам engipy (IP или имя). Проксирование
        идёт на её nginx, а не на uvicorn напрямую: там уже настроены статика,
        `/api/`, `client_max_body_size` и таймауты, которые знает владелец
        той машины.
      '';
    };

    upstreamPort = lib.mkOption {
      type = lib.types.port;
      default = 443;
      description = "Порт nginx на той машине (443 — она сама редиректит 80 → 443).";
    };

    upstreamHost = lib.mkOption {
      type = lib.types.str;
      default = cfg.upstream;
      description = ''
        Значение заголовка `Host` (и `server_name`, который ждёт nginx той
        машины). По умолчанию — сам адрес: на выделенной машине
        `server_name` и SAN сертификата — IP, а не домен.
      '';
    };

    upstreamTls = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Идти ли на ту машину по HTTPS. Да: её nginx отвечает на 80 редиректом
        308, и проксирование по 80 дало бы петлю с браузером.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.nginx.virtualHosts.${cfg.domain} = {
      forceSSL = true;
      enableACME = true;

      locations = {
        # Весь сайт — на ту машину. Никаких локальных root/try_files: если
        # наверху что-то отвалится, мы хотим ошибку, а не пустую страницу,
        # которую можно принять за «preview работает».
        "/" = {
          proxyPass = "${
            if cfg.upstreamTls then "https" else "http"
          }://${cfg.upstream}:${toString cfg.upstreamPort}";
          proxyWebsockets = true;
          extraConfig = ''
            auth_request /authelia;
            auth_request_set $authelia_user $upstream_http_remote_user;
            error_page 401 =302 https://${fqdn "authelia"}/?rd=$scheme://$host$request_uri;

            # SNI не отправляем: сертификат той машины выписан на IP, и
            # `proxy_ssl_server_name on` с адресом-IP смысла не имеет.
            # Проверку цепочки не включаем сознательно — сертификат короткий
            # (Let's Encrypt на IP, живёт ~7 дней), а канал идёт внутри нашего
            # же контура; это прокси для preview, не публичный API.
            proxy_ssl_server_name off;

            proxy_set_header Host ${cfg.upstreamHost};
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $remote_addr;
            proxy_set_header X-Forwarded-Proto https;
            proxy_set_header X-Forwarded-Host $host;

            # Те же лимиты, что у engipy.zeroq.su: xlsx-выгрузки и долгие
            # ответы /api/ (SBERT-подбор) не должны обрываться на прокси.
            client_max_body_size 51m;
            proxy_read_timeout 900s;
            proxy_send_timeout 900s;
          '';
        };

        # Forward-auth endpoint. Тело запроса в суб-запрос НЕ передаём: иначе
        # bodied POST ломается 500/408 (та же история, что в engipy-frontend).
        "= /authelia" = {
          extraConfig = ''
            internal;
            proxy_pass http://127.0.0.1:9091/api/authz/forward-auth;
            proxy_pass_request_body off;
            proxy_set_header Content-Length "";
            proxy_set_header X-Original-URL $request_uri;
            proxy_set_header X-Forwarded-Proto $scheme;
            proxy_set_header X-Forwarded-Host $host;
            proxy_set_header X-Forwarded-Method $request_method;
            proxy_set_header X-Forwarded-Uri $request_uri;
            proxy_set_header X-Forwarded-For $remote_addr;
            proxy_set_header Accept "application/json";
          '';
        };
      };
    };
  };
}
