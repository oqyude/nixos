# 2026-12-02: вход `nixpkgs-master` удалён из флейка

**Решение владельца:** «убрать пин на nixpkgs-master для brave и nginx — всё на
дефолт nixpkgs» (и opencode не должен тянуть master).

**Почему стало возможно.** Master держали три вещи, и все три закрылись в пине
`nixpkgs` e713fda (2026-11-29, NixOS 27.05.20261129):

| Причина держать master | Состояние в e713fda | Что сделано |
|---|---|---|
| `brave` выпилили из nixpkgs (f4a03c0, 2026-11-07: атрибут-`throw`), пакет брали из master | пакет снова есть — **1.100.59** (`nix eval …#brave.version`) | оверрайд `brave` в `overlays/pkgs.nix` удалён, `pkgs.brave` — из дефолтного nixpkgs |
| `nginxMainline` 1.31.8 (CVE-2026-123007), 1.31.9 был только в master | **1.31.10** (`nginxStable` 1.30.8) | `modules/nginx-mainline.nix` берёт `pkgs.nginxMainline`, аргумент `inputs` убран |
| opencode v2 жил только в master (PR #569770) | **2.4.1** в дефолтном nixpkgs | уже с 2026-11-09 `programs.opencode.package = pkgs.opencode`; комментарии поправлены |

Плюс вычищены мёртвые ссылки на master: неиспользуемый `master` в
`modules/server/nextcloud.nix`, закомментированный блок в
`modules/server/onlyoffice.nix`, исторические комментарии в `home/modules/opencode.nix`
и R1.19.

**Изменения.** `flake.nix` — вход удалён; `flake.lock` перегенерирован
(`nix flake lock` → `Removed input 'nixpkgs-master'`); оставшиеся nixpkgs-входы:
`nixpkgs`, `nixpkgs-fresh` (fresh-editor/mcat, см. `overlays/pkgs.nix`), транзитивные
`nixpkgs-lib`/`nixpkgs-docs`/`nixpkgs-for-bootstrap`.

**Проверка.** Все 6 `nixosConfigurations` (`atoridu`, `default`, `otreca`, `rydiwo`,
`sapphira`, `wsl`) эвалируются: `nix eval …config.system.build.toplevel.drvPath` — OK.
`services.nginx.package.version` = 1.31.10 на otreca и sapphira. Активировано на
otreca (gen 96) и sapphira (gen 882) 2026-12-02, `systemctl --failed` = 0.

**Если brave снова пропадёт из nixpkgs** — не возвращать master-вход: пинить пакет
отдельным минимальным входом (`nixpkgs` на конкретный rev) или снять `brave` из
`home/modules/packages.nix`; master как «moving target» запрещён (R1.5/ADR-0006,
«Зависимость от nixpkgs-master»).
