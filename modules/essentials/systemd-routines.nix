{
  config,
  pkgs,
  xlib,
  ...
}:
let
  # Nix/libcurl уважают HTTPS_PROXY + NO_PROXY: через прокси идёт только
  # то, что не перечислено в NO_PROXY (cachix); кеши/зеркала — напрямую.
  proxyUrl = "http://127.0.0.1:${toString xlib.net.ports.httpProxy}";
  noProxy = "localhost,127.0.0.1,::1,10.88.0.0/16,10.89.0.0/24,192.168.1.0/24,100.64.0.0/10,.local,.${xlib.net.domains.public},cache.nixos.org,cache.nixos.kz,mirror.yandex.ru";
in
{
  systemd = {
    services = {
      nixos-prebuild = {
        description = "Prebuild NixOS closure";
        serviceConfig = {
          CPUQuota = "20%";
          User = xlib.device.username;
          Group = "users";
          Nice = 10;
          Type = "oneshot";
          WorkingDirectory = "/tmp";
          Environment = [
            "HOME=${xlib.dirs.user-home}"
            "HTTP_PROXY=${proxyUrl}"
            "HTTPS_PROXY=${proxyUrl}"
            "http_proxy=${proxyUrl}"
            "https_proxy=${proxyUrl}"
            "NO_PROXY=${noProxy}"
            "no_proxy=${noProxy}"
          ];
          ExecStart = ''
            ${pkgs.nix}/bin/nix build --no-link /etc/nixos#nixosConfigurations.${config.networking.hostName}.config.system.build.toplevel
          '';
        };
        wantedBy = [ "multi-user.target" ];
      };
    };
    timers = {
      nixos-prebuild = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 04:00:00";
          Persistent = true;
        };
      };
    };
  };
}
