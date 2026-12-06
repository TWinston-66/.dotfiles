#!/usr/bin/env bash

# Runs inside the Fedora KDE container desktop-switch.sh builds, as root, with the repo at
# /dotfiles. Switches the desktop with desktop.sh's own functions and checks the packages,
# the login screen and the identity package after each switch.

set -euo pipefail

export DOTFILES_DIR=/dotfiles
source "$DOTFILES_DIR/lib/log.sh"
source "$DOTFILES_DIR/lib/dnf.sh"
source "$DOTFILES_DIR/lib/upstream.sh"
source "$DOTFILES_DIR/lib/desktop.sh"

fails=0
check() {
  if eval "$2"; then
    echo "PASS  $1"
  else
    echo "FAIL  $1"
    fails=$((fails + 1))
  fi
}

installed() { rpm -q --whatprovides "$@" >/dev/null 2>&1; }
none_installed() {
  local p
  for p in "$@"; do installed "$p" && return 1; done
  return 0
}
list() { read_list "$DOTFILES_DIR/packages/$1"; }
display_manager() { basename "$(readlink /etc/systemd/system/display-manager.service 2>/dev/null)" .service; }
identity() { rpm -qa --qf '%{NAME}\n' '*-release-identity-*'; }
switch_to() {
  echo
  echo "======== switching to $1 ========"
  DOTFILES_DESKTOP="$1"
  DESKTOP_REBOOT=""
  desktop_switch
  desktop_finish
}

echo "======== starting point ========"
check "starts as KDE" '[ "$(current_desktop)" = kde ]'
check "Plasma's login screen is the display manager" '[ "$(display_manager)" = plasmalogin ]'
check "KDE identity package" '[ "$(identity)" = fedora-release-identity-kde-desktop ]'

### PHASE A: the switch as the setup stores it, then back before the reboot ###
switch_to hyprland
check "KDE's removal is stored as an offline transaction" 'kde_removal_stored'
check "the reboot is the offline one" '[ "$DESKTOP_REBOOT" = offline ]'
check "Plasma still installed until the reboot" 'installed plasma-workspace'
check "Hyprland's packages installed" 'installed $(list fedora-hyprland.txt)'
check "greetd is the display manager" '[ "$(display_manager)" = greetd ]'
check "greetd runs tuigreet, in Gruvbox" 'grep -qx "command = \"/usr/local/bin/tuigreet-gruvbox\"" /etc/greetd/config.toml && cmp -s "$DOTFILES_DIR/greetd/tuigreet-gruvbox" /usr/local/bin/tuigreet-gruvbox'
check "tuigreet can remember, in a folder greetd owns" '[ "$(stat -c %U /var/lib/greetd)" = greetd ]'
check "basic identity in place of KDE's" '[ "$(identity)" = fedora-release-identity-basic ]'
check "kept packages marked as installed on purpose" \
  '[ -z "$(dnf repoquery --installed --qf "%{name} %{reason}\n" $(list fedora-kde-keep.txt) 2>/dev/null | grep -v " User$")" ]'

switch_to hyprland
check "the pending switch counts as Hyprland, so the prompt offers it first" '[ "$(current_desktop)" = hyprland ]'
check "a second run stores nothing more and waits for the reboot" '[ "$DESKTOP_REBOOT" = offline ] && [ -e "$DNF_OFFLINE_STATE" ]'

# Any other change to the packages makes dnf drop the stored removal, as an upgrade did.
dnf install -y -q tree >/dev/null 2>&1
check "a change to the packages makes the stored removal stale" '! kde_removal_stored'
switch_to hyprland
check "the next run stores it again" 'kde_removal_stored && [ "$DESKTOP_REBOOT" = offline ]'

switch_to kde
check "switching back before the reboot drops the stored removal" '[ ! -e "$DNF_OFFLINE_STATE" ]'
check "Plasma installed" 'installed plasma-workspace'
check "Hyprland removed" 'none_installed hyprland waybar hyprlock'
check "Plasma's login screen is back" '[ "$(display_manager)" = plasmalogin ]'
check "KDE identity package back" '[ "$(identity)" = fedora-release-identity-kde-desktop ]'

### PHASE B: as if each reboot happened, with offline transactions run at once ###
# dnf's offline transactions run during a reboot, which a container doesn't have: this
# wrapper, ahead of dnf on PATH (sudo's too), runs them straight away instead.
cat >/usr/local/bin/dnf <<'EOF'
#!/bin/bash
args=()
for a in "$@"; do [ "$a" = --offline ] || args+=("$a"); done
exec /usr/bin/dnf "${args[@]}"
EOF
chmod +x /usr/local/bin/dnf
hash -r

switch_to hyprland
check "Plasma removed" 'none_installed plasma-workspace plasma-desktop kwin plasma-login-manager kscreenlocker'
check "now Hyprland" '[ "$(current_desktop)" = hyprland ]'
check "Hyprland's packages installed" 'installed $(list fedora-hyprland.txt)'
check "kept packages still installed" 'installed $(list fedora-kde-keep.txt)'
check "common.txt and fedora.txt still installed" 'installed $(grep -vx -f <(echo texlive-scheme-full; echo gping; echo ghostty) <(list common.txt; list fedora.txt))'
check "greetd is the display manager" '[ "$(display_manager)" = greetd ]'
echo "-- left installed with kde in the name:"
rpm -qa --qf '%{NAME}\n' | grep -i -E '^(kde|plasma|kwin|kf6-k?wayland)' | sort | column -c 120 || true

switch_to hyprland
check "a second run changes nothing" '[ -z "$DESKTOP_REBOOT" ]'
check "and removes what only Plasma needed" 'none_installed konsole plasma-systemsettings plasma-discover kolourpaint'
check "but not what the setup keeps" 'installed $(list fedora-kde-keep.txt) $(list fedora-hyprland.txt)'

switch_to kde
dnf_remove "$DOTFILES_DIR/packages/fedora-remove.txt"
check "Plasma installed" 'installed plasma-workspace plasma-desktop kwin plasma-login-manager'
check "now KDE" '[ "$(current_desktop)" = kde ]'
check "Hyprland and its own tools removed" 'none_installed hyprland hyprlock hypridle hyprpolkitagent xdg-desktop-portal-hyprland waybar SwayNotificationCenter fuzzel qt6ct'
echo "-- left from fedora-hyprland.txt: $(rpm -qa --qf '%{NAME}\n' | grep -Fx -f <(list fedora-hyprland.txt) | sort | tr '\n' ' ')"
check "what's left of it, KDE needs, and none of it marked as installed on purpose" \
  '[ -z "$(dnf repoquery --installed --qf "%{name} %{reason}\n" $(list fedora-hyprland.txt) 2>/dev/null | grep " User$")" ]'
check "greetd kept, but not the display manager" 'installed greetd tuigreet && [ "$(display_manager)" = plasmalogin ]'
check "KDE identity package back" '[ "$(identity)" = fedora-release-identity-kde-desktop ]'
check "fedora-remove.txt's apps stay removed" 'none_installed kmail kontact neochat kwrite'

switch_to kde
check "a second run changes nothing" '[ -z "$DESKTOP_REBOOT" ]'

echo
if [ "$fails" -eq 0 ]; then echo "ALL PASSED"; else echo "$fails FAILED"; fi
exit "$fails"
