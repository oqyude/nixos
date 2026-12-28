{
  config,
  inputs,
  lib,
  pkgs,
  xlib,
  ...
}:
let
  storage = xlib.helpers.mkServiceStorage {
    name = "postgresql";
    user = "postgres";
    group = "postgres";
    mode = "0760";
  };
in
{
  services = {
    postgresql = {
      enable = true;
      package = pkgs.postgresql_17;

      # Курсовая webapp (modules/server/webapp.nix): отдельная роль и БД
      # `webapp`; сервис под системным пользователем webapp ходит по
      # peer через сокет (без пароля).
      ensureDatabases = [ "webapp" ];
      ensureUsers = [
        {
          name = "webapp";
          ensureDBOwnership = true;
        }
      ];
      # Разработка идёт под oqyude: разрешаем ему подключаться как webapp
      # (peer map). Продовый сервис (системный пользователь webapp) идёт
      # по дефолтному peer.
      authentication = ''
        local webapp webapp peer map=webapp-oqyude
      '';
      identMap = ''
        webapp-oqyude oqyude webapp
        webapp-oqyude webapp webapp
      '';
    };
    # Дампы — на архивный диск, рядом с rsync-зеркалом (решение владельца
    # 2026-12-03: «через postgresql бэкапы как дополнительная мера, на этот
    # же диск, куда делается rsync зеркало»). Зеркало не выключается: это
    # две независимые копии, а не замена одной другой.
    #
    # 03:20, а не «daily» как у rsync-archivesta (modules/server/systemd.nix,
    # OnCalendar = "daily" = 00:00): дамп и зеркало не должны одновременно
    # читать один и тот же живой PostgreSQL и писать на один и тот же диск.
    postgresqlBackup = {
      enable = true;
      location = "${xlib.dirs.archive-drive}/postgresql";
      startAt = "*-*-* 03:20:00";
      compression = "zstd";
    };
  };

  systemd = storage.systemd // {
    # `unitConfig` → `[Unit]`: `ConditionPathIsMountPoint` is a unit-level
    # directive and is ignored by systemd in `[Service]` (T4/R1.2).
    services.postgresql.unitConfig = xlib.helpers.mkStorageGuard xlib;

    # Юнит дампов (имя задаёт nixpkgs: `postgresqlBackup` при backupAll).
    # Якорь защиты — архивный диск, а не server-home: если /mnt/archive не
    # смонтирован, дамп уйдёт в пустой каталог на корневой ФС и потеряется.
    # mkStorageGuard берётся как есть (он же отключает guard на vds), якорь
    # переопределяется на архивный том.
    services.postgresqlBackup.unitConfig = (xlib.helpers.mkStorageGuard xlib) // {
      ConditionPathIsMountPoint = [ xlib.dirs.archive-drive ];
      RequiresMountsFor = [ xlib.dirs.archive-drive ];
    };
  };
}
