# Per-project devshells. Each entry here is a self-contained mkShell that
# can be entered with `nix develop .#<name>`.
#
# Why this lives in the nixos flake: a project devshell kept here reuses the
# same node/python/chromium toolchain that NixOS uses without polluting the
# project itself with a flake.
{ inputs, ... }@_flakeContext:
let
  system = "x86_64-linux";
  pkgs = import inputs.nixpkgs {
    inherit system;
    config = {
      allowUnfree = true;
    };
  };
in
{
  devShells.${system} = {
    # `nix develop .#ci` -> the tool set a Gitea Actions job on sapphira
    # needs. Same list as the runner's hostPackages (lib/ci-tools.nix), so a
    # workflow can get the tools it needs without a nixos-rebuild:
    #
    #   nix develop /etc/nixos#ci --command bash -c 'echo $PATH'
    #
    # The runner's own PATH is fixed in the systemd unit at activation time,
    # and changing it needs `nixos-rebuild switch` on the host. The workflows
    # in oqyude/winos therefore take the PATH from this devshell instead --
    # jq (scripts/update-manifest.sh) and pwsh (scripts/update-kvrt.ps1) are
    # not in the runner's default set, and `nix-shell -p` is not a fallback
    # on sapphira (empty nix registry, no channels).
    ci = pkgs.mkShell {
      name = "gitea-ci-devshell";

      buildInputs = import ../lib/ci-tools.nix { inherit pkgs; };

      shellHook = ''
        # stderr on purpose: a workflow captures stdout of
        # `nix develop ... --command bash -c 'printf %s "$PATH"'` to take the
        # devshell's PATH, and a banner on stdout would end up inside it.
        echo "[ci-devshell] jq:   $(command -v jq || echo MISSING)" >&2
        echo "[ci-devshell] pwsh: $(command -v pwsh || echo MISSING)" >&2
      '';
    };

    # `nix develop .#fmt` -> инструменты форматирования репозитория:
    # treefmt + nixfmt + shfmt + shellcheck. Конфиг — treefmt.toml в корне.
    #
    #   nix develop .#fmt --command treefmt          # применить стиль
    #   nix develop .#fmt --command treefmt --fail-on-change .
    #
    # Лишний `--` перед флагами НЕ нужен и ломает команду: `nix develop
    # --command` передаёт его treefmt'у как позиционный аргумент, и тот
    # пытается обойти каталог с именем "--fail-on-change"
    # ("failed to create walker"). Проверено 2026-11-15.
    #
    # Почему devshell, а не output `formatter` флейка (который дал бы
    # `nix fmt`): на закреплённом nixpkgs `nix flake check` падает с
    # "'outPath' is not a valid system type" на любом derivation-выводе,
    # включая `formatter = pkgs.hello`. Подробности — в flake.nix и README.
    fmt = pkgs.mkShell {
      name = "nixos-fmt-devshell";

      buildInputs = with pkgs; [
        treefmt
        nixfmt
        shfmt
        shellcheck
      ];

      shellHook = ''
        echo "[fmt-devshell] treefmt:   $(command -v treefmt)" >&2
        echo "[fmt-devshell] nixfmt:    $(command -v nixfmt)" >&2
        echo "[fmt-devshell] shfmt:     $(command -v shfmt)" >&2
        echo "[fmt-devshell] shellcheck: $(command -v shellcheck)" >&2
        echo "[fmt-devshell] конфиг:    treefmt.toml в корне репозитория" >&2
      '';
    };

  };
}
