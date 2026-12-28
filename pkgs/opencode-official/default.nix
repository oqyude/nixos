# Official upstream `opencode` release binary for x86_64-linux.
#
# Why not pkgs.opencode: nixpkgs builds opencode with `--skip-web-ui`
# (pkgs/by-name/op/opencode/package.nix: build.ts --skip-web-ui), so the
# embedded asset archive is empty and `opencode serve` answers 404 for `/`
# (the Rune/WASM Web UI needs index.html, boot.js, app.js, app_bg.wasm).
# The official release tarball embeds the Web UI. Same version as the nixpkgs
# pin (2.6.7). Remove this package when nixpkgs builds the Web UI itself.
#
# The binary is a glibc ELF with interpreter /lib64/ld-linux-x86-64.so.2;
# sapphira has programs.nix-ld.enable = true (modules/essentials/packages.nix),
# which resolves that interpreter (verified 2026-12-28).
{ pkgs }:
pkgs.stdenvNoCC.mkDerivation rec {
  pname = "opencode-official";
  version = "2.6.7";

  src = pkgs.fetchurl {
    url = "https://github.com/anomalyco/opencode/releases/download/v${version}/opencode-linux-x64.tar.gz";
    hash = "sha256-Uoyo8x4SYKwS46GJgidjf+xSVP0ChvC1bb50C4uochc=";
  };

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  nativeBuildInputs = [ pkgs.makeWrapper ];

  installPhase = ''
    runHook preInstall
    install -Dm755 opencode $out/bin/opencode
    wrapProgram $out/bin/opencode \
      --set OPENCODE_DISABLE_AUTOUPDATE true \
      --suffix PATH : ${pkgs.lib.makeBinPath [ pkgs.ripgrep ]}
    runHook postInstall
  '';

  meta = with pkgs.lib; {
    description = "OpenCode CLI/web server from the official upstream release (embeds the Web UI)";
    homepage = "https://github.com/anomalyco/opencode";
    license = licenses.mit;
    mainProgram = "opencode";
    platforms = [ "x86_64-linux" ];
  };
}
