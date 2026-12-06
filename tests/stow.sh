#!/usr/bin/env bash

# Tests stow_packages across desktop switches (Hyprland, KDE, Hyprland) on Fedora, in a
# throwaway HOME: each desktop's links come and go with it, and a link left by an earlier
# layout (plasma.conf from when it was in the fedora package) is cleared rather than left
# dangling. Needs only stow; nothing outside the temporary HOME changes.

set -euo pipefail

export DOTFILES_DIR
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOME="$(mktemp -d)"
export HOME DOTFILES_OS=fedora
trap 'rm -rf "$HOME"' EXIT

source "$DOTFILES_DIR/lib/log.sh"
source "$DOTFILES_DIR/lib/stow.sh"
has_gum() { return 1; }

fails=0
check() {
  if eval "$2"; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi
}

tray="$HOME/.config/systemd/user/tailscale-systray.service.d"
mkdir -p "$tray"
ln -s "../../../../$(basename "$DOTFILES_DIR")/fedora/.config/systemd/user/tailscale-systray.service.d/plasma.conf" \
  "$tray/plasma.conf"
# A file of the user's own, which Stow would replace, is backed up.
mkdir -p "$HOME/.config/hypr"
echo "mine" >"$HOME/.config/hypr/hyprland.lua"

for desktop in hyprland kde hyprland; do
  echo "-- stowing for $desktop"
  DOTFILES_DESKTOP=$desktop stow_packages >/dev/null
  check "no dangling links" '[ -z "$(find "$HOME" -path "$HOME/.dotfiles-backup" -prune -o -xtype l -print)" ]'
  if [ "$desktop" = hyprland ]; then
    check "Hyprland's config linked" '[ -L "$HOME/.config/hypr/hyprland.lua" ] && [ -e "$HOME/.config/hypr/hyprland.lua" ]'
    check "the shared tray drop-in, not Plasma's" '[ -e "$tray/tray.conf" ] && [ ! -e "$tray/plasma.conf" ] && [ ! -L "$tray/plasma.conf" ]'
  else
    check "Hyprland's config unlinked" '[ ! -e "$HOME/.config/hypr/hyprland.lua" ]'
    check "Plasma's tray drop-in, with the shared one" '[ -e "$tray/plasma.conf" ] && [ -e "$tray/tray.conf" ]'
  fi
done
echo "-- stowing for hyprland on Fedora Asahi"
DOTFILES_DESKTOP=hyprland DOTFILES_ASAHI=1 stow_packages >/dev/null
check "the asahi package linked alongside the desktop's" \
  '[ -e "$HOME/.config/ghostty/machine" ] && [ -e "$HOME/.config/hypr/hyprland.lua" ]'
check "the user's own hyprland.lua backed up" \
  'grep -qx mine "$(find "$HOME/.dotfiles-backup" -name hyprland.lua -type f | head -n 1)"'

[ "$fails" -eq 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
exit "$fails"
