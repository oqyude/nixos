{
  config,
  inputs,
  pkgs,
  xlib,
  ...
}:
let
  # см. flake.nix: nixpkgs-previous — calibre-web 0.6.27 из прежнего пина
  # (23bf3288, gen 893): пакет уже собран и валиден в store sapphira.
  # В пине cdaea047fcab calibre-web не собирается — python314-зависимости
  # (sqlalchemy 2.1.10 не проходит runtime-deps check). Убрать, когда
  # nixpkgs починит сборку.
  previous = inputs.nixpkgs-previous.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  libraryDir = "${xlib.dirs.services-mnt-folder}/calibre-web-library";
  sourceDir = "${xlib.dirs.services-mnt-folder}/calibre-web";
  targetDir = "/var/lib/calibre-web";
in
{
  services = {
    calibre-web = {
      package = previous.calibre-web;
      enable = true;
      # dataDir = "${xlib.dirs.services-mnt-folder}/calibre-web";
      options = {
        calibreLibrary = "${libraryDir}";
        enableBookUploading = true;
        enableKepubify = true;
        enableBookConversion = false;
      };
      listen.ip = "0.0.0.0";
      listen.port = 8083;
      openFirewall = true;
    };
    # calibre-server = {
    #   enable = true;
    #   port = 8091;
    #   host = "0.0.0.0";
    #   openFirewall = true;
    #   user = "calibre-web";
    #   group = "calibre-web";
    #   libraries = [
    #     "/var/lib/calibre-server"
    #   ];
    # };
  };

  systemd = {
    tmpfiles.rules =
      xlib.helpers.mkTmpDirs {
        dir = libraryDir;
        mode = "0755";
        user = "calibre-web";
        group = "calibre-web";
        types = [
          "d"
          "Z"
        ];
      }
      ++ xlib.helpers.mkTmpDirs {
        dir = sourceDir;
        mode = "0755";
        user = "calibre-web";
        group = "calibre-web";
        types = [
          "d"
          "Z"
        ];
      };
    # `unitConfig` → `[Unit]`: `ConditionPathIsMountPoint` is a unit-level
    # directive and is ignored by systemd in `[Service]` (T4/R1.2).
    services."calibre-web".unitConfig = xlib.helpers.mkStorageGuard xlib;
  };

  fileSystems = xlib.helpers.mkBindMount {
    what = sourceDir;
    where = targetDir;
  };
}
