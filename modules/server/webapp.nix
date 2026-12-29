{
  config,
  lib,
  pkgs,
  xlib,
  ...
}:
# webapp.zeroq.su — курсовая «Приложение для учёта посещаемости занятий»
# (React + Vite / Fastify / PostgreSQL), хост sapphira.
#
# Раскладка на хосте (кладётся вручную/скриптом деплоя):
#   /var/lib/webapp/server/  — бэкенд (src/server.js + node_modules)
#   /var/lib/webapp/web/     — собранный Vite-бандл (index.html + assets/)
#
# nginx: `/api/` → Fastify на 127.0.0.1:3010, `/` → статика Vite с
# SPA-fallback на index.html; оба location под Authelia forward-auth
# (wildcard *.zeroq.su уже покрыт в modules/server/authelia.nix).
# PostgreSQL: БД и роль `webapp` создаются в modules/server/postgresql.nix.
let
  cfg = config.host.webapp;
  fqdn = name: "${name}.${xlib.net.domains.public}";
in
{
  options.host.webapp = {
    enable = lib.mkEnableOption ''
      Курсовая webapp (учёт посещаемости): systemd-сервис Fastify +
      nginx vhost webapp.zeroq.su за Authelia.
    '';

    domain = lib.mkOption {
      type = lib.types.str;
      default = fqdn "webapp";
      description = "Домен для vhost.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3010;
      description = "Порт Fastify на 127.0.0.1 (3000 занят gitea).";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/webapp";
      description = "Каталог приложения: server/ (бэкенд) и web/ (Vite-сборка).";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "webapp";
      description = "Системный пользователь сервиса (он же роль и БД PostgreSQL).";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users.${cfg.user} = {
      isSystemUser = true;
      group = cfg.user;
      home = cfg.dataDir;
      createHome = true;
      # nginx (user nginx) должен уметь пройти в /var/lib/webapp и читать web/;
      # createHome по умолчанию делает 0700 — из-за этого была ошибка 500
      # «stat index.html failed (13: Permission denied)».
      homeMode = "0755";
      description = "Class attendance web app (coursework) service account";
    };
    users.groups.${cfg.user} = { };

    # Для уже существующего каталога: users-активация режим не меняет.
    system.activationScripts.${cfg.user}DataDir = {
      text = ''
        if [ -d ${cfg.dataDir} ]; then
          chmod 0755 ${cfg.dataDir} || echo "warning: не удалось изменить режим ${cfg.dataDir}" >&2
        fi
      '';
      deps = [ "users" ];
    };

    systemd.tmpfiles.rules = [
      "d ${cfg.dataDir} 0755 ${cfg.user} ${cfg.user} - -"
      "d ${cfg.dataDir}/web 0755 ${cfg.user} ${cfg.user} - -"
    ];

    systemd.services.webapp = {
      description = "Class attendance web app (Fastify)";
      wantedBy = [ "multi-user.target" ];
      after = [
        "network.target"
        "postgresql.service"
      ];
      requires = [ "postgresql.service" ];

      environment = {
        NODE_ENV = "production";
        HOST = "127.0.0.1";
        PORT = toString cfg.port;
        # Peer-аутентификация через unix-сокет: системный пользователь
        # webapp = роль webapp, пароля в конфиге нет.
        PGHOST = "/run/postgresql";
        PGPORT = "5432";
        PGUSER = cfg.user;
        PGDATABASE = cfg.user;
      };

      serviceConfig = {
        User = cfg.user;
        Group = cfg.user;
        WorkingDirectory = cfg.dataDir;
        ExecStart = "${pkgs.nodejs-slim_22}/bin/node ${cfg.dataDir}/server/src/server.js";
        Restart = "on-failure";
        RestartSec = "2s";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [ cfg.dataDir ];
      };
    };

    services.nginx.virtualHosts.${cfg.domain} = {
      forceSSL = true;
      enableACME = true;

      locations = {
        "/api/" = {
          proxyPass = "http://127.0.0.1:${toString cfg.port}";
          proxyWebsockets = true;
          extraConfig = ''
            auth_request /authelia;
            auth_request_set $authelia_user $upstream_http_remote_user;
            error_page 401 =302 https://${fqdn "authelia"}/?rd=$scheme://$host$request_uri;
            client_max_body_size 10m;
          '';
        };
        "/" = {
          root = "${cfg.dataDir}/web";
          tryFiles = "$uri $uri/ /index.html";
          index = "index.html";
          extraConfig = ''
            auth_request /authelia;
            auth_request_set $authelia_user $upstream_http_remote_user;
            error_page 401 =302 https://${fqdn "authelia"}/?rd=$scheme://$host$request_uri;
          '';
        };
        "= /authelia" = {
          extraConfig = ''
            internal;
            proxy_pass http://127.0.0.1:${toString xlib.net.ports.authelia}/api/authz/forward-auth;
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
