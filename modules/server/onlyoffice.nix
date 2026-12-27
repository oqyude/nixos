{
  config,
  inputs,
  lib,
  pkgs,
  xlib,
  ...
}:
let
  # см. flake.nix: nixpkgs-previous — onlyoffice 10.0.0 из старого пина
  # (nodejs-slim_24, V8 с Context::GetIsolate; всё уже собрано в store).
  previous = inputs.nixpkgs-previous.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  services.onlyoffice = {
    enable = true;
    package = previous.onlyoffice-documentserver;
    x2t = previous.onlyoffice-documentserver.passthru.x2t;
    hostname = "office.${xlib.net.domains.public}";
    port = 8090;
    allowLocalConnections = true;
    wopi = true;
    jwtSecretFile = config.sops.secrets.onlyoffice-jwt.path;
    securityNonceFile = config.sops.secrets.onlyoffice-nonce.path;
  };
  sops.secrets = {
    onlyoffice-nonce = {
      format = "yaml";
      key = "nonce";
      sopsFile = ./secrets/onlyoffice.yaml;
      owner = "onlyoffice";
      group = "onlyoffice";
      mode = "0650";
    };
    onlyoffice-jwt = {
      format = "yaml";
      key = "jwt";
      sopsFile = ./secrets/onlyoffice.yaml;
      owner = "onlyoffice";
      group = "onlyoffice";
      mode = "0650";
    };
  };
}
