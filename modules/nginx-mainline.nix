# nginx для всех хостов: mainline из ОБЫЧНОГО nixpkgs.
#
# Причина выбора mainline — CVE-2026-123007 (HTTP/2 flow control, heap buffer
# overflow, CVSS 3.1 = 8.1, CVSS 4.0 = 9.2): уязвимы 1.30.0–1.30.6 и
# 1.31.0–1.31.8, исправлено в 1.30.7 / 1.31.9.
#
# 2026-12-02: master-инпут больше не используется (вход удалён из flake.nix,
# R1.5). Пин nixpkgs e713fda отдаёт nginxMainline **1.31.10** и nginxStable
# 1.30.8 — оба уже содержат фикс. Оставляем явный mainline, чтобы версия не
# зависела от того, куда переедет `pkgs.nginx` (alias на stable).
#
# Модуль импортирует `defaultModule` (NixOS-хосты: sapphira, rydiwo, vds).
# В `strictModule` его НЕТ: strict используется nix-on-droid (`configurations/
# mobile.nix`), где нет ни `services.nginx`, ни аргумента `inputs` — импорт
# ронял `nixOnDroidConfigurations.epral` (найдено 2026-11-26).
{ pkgs, ... }:
{
  services.nginx.package = pkgs.nginxMainline;
}
