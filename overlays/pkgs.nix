{
  inputs,
  ...
}:
self: super: {
  rovr = inputs.self.packages.x86_64-linux.rovr;
  pcbu-desktop = inputs.self.packages.x86_64-linux.pcbu-desktop;
  opencode-official = inputs.self.packages.x86_64-linux.opencode-official;

  # fresh-editor 0.5.4 (nixpkgs f4a03c0) не собирается: cargo-setup-hook
  # безусловно экспортирует RUSTONIG_SYSTEM_LIBONIG=1, а пакет не тянет
  # oniguruma, и onig_sys падает на `pkg-config --libs oniguruma`. В nixpkgs
  # master на 2026-11-09 не исправлено. Поэтому берём пакет из
  # inputs.nixpkgs-fresh (последний rev nixos-unstable с fresh-editor 0.5.3;
  # он уже собран на sapphira). Убрать вместе с inputs.nixpkgs-fresh, когда
  # пин nixpkgs получит исправленный пакет.
  fresh-editor = inputs.nixpkgs-fresh.legacyPackages.${super.stdenv.hostPlatform.system}.fresh-editor;

  # mcat 0.6.7 — та же поломка: hook ставит AWS_LC_SYS_USE_SYSTEM=1, а пакет
  # не тянет системный AWS-LC -> aws-lc-sys падает на этапе build. В 0.6.5
  # (nixpkgs-fresh) этой зависимости нет. Убрать вместе с fresh-editor.
  mcat = inputs.nixpkgs-fresh.legacyPackages.${super.stdenv.hostPlatform.system}.mcat;

  # python3.14 (nixpkgs cdaea047fcab): doc-вывод (python3.14-3.14.11-doc)
  # падает в sphinx 9.2 — search_scorer.js ищется по относительному пути
  # (NixOS/nixpkgs#607229). В master исправлено preBuildSphinx в сборке
  # доков; переносим сюда.
  # Правки flask-principal / flask-dance / comicapi убраны: они были нужны
  # только для сборки calibre-web в новом пине, а calibre-web теперь берётся
  # из nixpkgs-previous (см. modules/server/calibre-web.nix).
  python314 = super.python314.overrideAttrs (old: {
    passthru = (old.passthru or { }) // {
      doc = old.passthru.doc.overrideAttrs (_: {
        preBuildSphinx = if super.python314.pythonAtLeast "3.14" then "ln -s Doc/tools tools" else null;
      });
    };
  });

  # brave: в пине nixpkgs e713fda (2026-11-29) пакет снова на месте
  # (1.100.59), поэтому master-оверрайд не нужен. 2026-12-02 вход
  # `nixpkgs-master` удалён из flake.nix целиком (R1.5).

  # The SDDM themes shipped by whitesur-kde (2024-11-18) are forks of the
  # breeze greeter theme and still instantiate `VirtualKeyboardLoader`, a type
  # that plasma-workspace >= 6.6 removed from org.kde.breeze.components in
  # favour of the KWin virtual-keyboard integration. sddm-greeter-qt6 refuses
  # to load such a theme and silently falls back to the plain embedded one:
  #   Main.qml:316:9: VirtualKeyboardLoader is not a type
  #   Fallback to embedded theme
  # (seen on rydiwo). Rewrite the loader to the API the current breeze theme
  # uses; see overlays/patch-whitesur-sddm.pl.
  whitesur-kde = super.whitesur-kde.overrideAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ super.perl ];
    postPatch = (old.postPatch or "") + ''
      for f in sddm/*/Main.qml; do
        ${super.perl}/bin/perl ${./patch-whitesur-sddm.pl} "$f"
      done
    '';
  });
}
