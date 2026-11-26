{
  config,
  pkgs,
  xlib,
  ...
}:
# CoreDNS — the authoritative server for the `zeroq.su` (public) and
# `home.arpa` (LAN-only) zones.
#
# Every address here comes from the fleet registry (lib/xlib/net.nix): the
# zone and the nginx vhosts have to agree, and a DHCP lease that moved must
# not leave half of the zone pointing at the old machine.
let
  # Zone names and records come from the fleet registry (lib/xlib/net.nix).
  fqdn = name: "${name}.${xlib.net.domains.public}";
  lan = name: "${name}.${xlib.net.domains.internal}";
in
{
  services.coredns = {
    enable = true;
    config = ''
      ${xlib.net.domains.public}:53 {
          hosts {
              ${xlib.net.hosts.otreca.public} ${fqdn "x"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "authelia"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "calibre"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "dns"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "flux"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "git"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "glances"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "herdr"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "homebox"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "immich"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "kuma"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "navidrome"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "nextcloud"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "open"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "office"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "pdf"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "syncthing"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "talk"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "turn"}
              ${xlib.net.hosts.sapphira.lan} ${fqdn "vtimeline"}
              fallthrough
          }
          cache 300
          log
      }
      ${xlib.net.domains.internal}:53 {
          hosts {
              ${xlib.net.hosts.vetymae.lan} ${lan "vetymae"}
              ${xlib.net.hosts.sapphira.lan} ${lan "ca"}
              ${xlib.net.hosts.sapphira.lan} ${lan "calibre"}
              ${xlib.net.hosts.sapphira.lan} ${lan "dns"}
              ${xlib.net.hosts.sapphira.lan} ${lan "flux"}
              ${xlib.net.hosts.sapphira.lan} ${lan "git"}
              ${xlib.net.hosts.sapphira.lan} ${lan "glances"}
              ${xlib.net.hosts.sapphira.lan} ${xlib.net.domains.internal}
              ${xlib.net.hosts.sapphira.lan} ${lan "homebox"}
              ${xlib.net.hosts.sapphira.lan} ${lan "immich"}
              ${xlib.net.hosts.sapphira.lan} ${lan "kuma"}
              ${xlib.net.hosts.sapphira.lan} ${lan "navidrome"}
              ${xlib.net.hosts.sapphira.lan} ${lan "nextcloud"}
              ${xlib.net.hosts.sapphira.lan} ${lan "office"}
              ${xlib.net.hosts.sapphira.lan} ${lan "pdf"}
              ${xlib.net.hosts.sapphira.lan} ${lan "sapphira"}
              ${xlib.net.hosts.sapphira.lan} ${lan "syncthing"}
              fallthrough
          }
          cache 300
          log
      }
      .:53 {
          forward . ${xlib.net.hosts.router.lan} ${xlib.net.dns.cloudflare}
          cache 300
      }
    '';
  };
}
