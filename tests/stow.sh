#!/usr/bin/env bash

# Tests stow_packages on Fedora, in a throwaway HOME: both desktops' links, GTK's from the
# fedora package, and a link left by an earlier layout (plasma.conf from when it was in the
# fedora package) cleared rather than left dangling. Needs only stow; nothing outside the
# temporary HOME changes.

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
linked() { [ -L "$HOME/$1" ] && [ -e "$HOME/$1" ]; }

repo="../../../../$(basename "$DOTFILES_DIR")"
tray="$HOME/.config/systemd/user/tailscale-systray.service.d"
mkdir -p "$tray" "$HOME/.config/gtk-4.0"
ln -s "$repo/fedora/.config/systemd/user/tailscale-systray.service.d/plasma.conf" "$tray/plasma.conf"
# GTK's link from when it was in the hyprland package.
ln -s "../../$(basename "$DOTFILES_DIR")/hyprland/.config/gtk-4.0/gtk.css" "$HOME/.config/gtk-4.0/gtk.css"
# A file of the user's own, which Stow would replace, is backed up.
mkdir -p "$HOME/.config/hypr"
echo "mine" >"$HOME/.config/hypr/hyprland.lua"

for run in first second; do
  echo "-- stowing ($run run)"
  stow_packages >/dev/null
  check "no dangling links" '[ -z "$(find "$HOME" -path "$HOME/.dotfiles-backup" -prune -o -xtype l -print)" ]'
  check "Hyprland's config linked" 'linked .config/hypr/hyprland.lua'
  check "both tray drop-ins linked" 'linked "${tray#"$HOME"/}/tray.conf" && linked "${tray#"$HOME"/}/plasma.conf"'
  check "Blueman's autostart hidden for Plasma" 'linked .config/autostart/blueman.desktop'
  check "Plasma clears what Hyprland leaves in systemd" 'linked .config/plasma-workspace/env/hyprland-env.sh'
  check "GTK's configs linked from the fedora package" \
    'linked .config/gtk-4.0/gtk.css && linked .config/gtk-3.0/settings.ini && [[ "$(readlink "$HOME/.config/gtk-4.0/gtk.css")" == */fedora/* ]]'
  check "GTK's old link removed, not backed up" '[ -z "$(find "$HOME/.dotfiles-backup" -name gtk.css 2>/dev/null)" ]'
done
echo "-- stowing on Fedora Asahi"
DOTFILES_ASAHI=1 stow_packages >/dev/null
check "the asahi package linked alongside the desktops'" \
  'linked .config/ghostty/machine && linked .config/hypr/machine.lua && linked .config/hypr/hyprland.lua'
check "the user's own hyprland.lua backed up" \
  'grep -qx mine "$(find "$HOME/.dotfiles-backup" -name hyprland.lua -type f | head -n 1)"'

[ "$fails" -eq 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
exit "$fails"
