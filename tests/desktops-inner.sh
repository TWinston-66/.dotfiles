#!/usr/bin/env bash

# Runs inside the Fedora KDE container desktops.sh builds, as root, with the repo at
# /dotfiles. Installs both desktops with desktop.sh's own function from each starting point
# a machine can be in: Fedora KDE as installed, KDE's removal stored for the next boot by
# an earlier setup that kept one desktop at a time, and Hyprland alone after that reboot.
# Before that it checks the package lists name only what Fedora and Flathub have, and after,
# that removing fedora-remove.txt's apps leaves both desktops whole.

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
list() { read_list "$DOTFILES_DIR/packages/$1"; }
display_manager() { basename "$(readlink /etc/systemd/system/display-manager.service 2>/dev/null)" .service; }
identity() { rpm -qa --qf '%{NAME}\n' '*-release-identity-*'; }
install_both() {
  echo
  echo "======== installing both desktops ($1) ========"
  GREETER_CHANGED=""
  desktops_install
}
both_installed() {
  check "Plasma installed" 'installed plasma-workspace plasma-desktop kwin'
  check "Hyprland's packages installed" 'installed $(list fedora-hyprland.txt)'
  check "greetd is the display manager" '[ "$(display_manager)" = greetd ]'
  check "Plasma's login screen disabled" '! systemctl is-enabled --quiet plasmalogin 2>/dev/null'
  check "greetd runs tuigreet, in Gruvbox" 'grep -qx "command = \"/usr/local/bin/tuigreet-gruvbox\"" /etc/greetd/config.toml && cmp -s "$DOTFILES_DIR/greetd/tuigreet-gruvbox" /usr/local/bin/tuigreet-gruvbox'
  check "tuigreet lists both sessions" '[ -e /usr/share/wayland-sessions/plasma.desktop ] && [ -e /usr/share/wayland-sessions/hyprland.desktop ]'
  check "KDE identity package" '[ "$(identity)" = fedora-release-identity-kde-desktop ]'
}
# Puts the machine where an earlier setup left it on choosing Hyprland: the basic identity,
# which leaves Plasma removable, greetd as the display manager, and Plasma's removal, run
# with the rest of dnf's arguments.
hyprland_alone() {
  dnf swap -y -q fedora-release-identity-kde-desktop fedora-release-identity-basic >/dev/null
  systemctl disable -q plasmalogin
  systemctl enable -q --force greetd
  dnf remove -y -q "$@" @kde-desktop @kde-apps @kde-media \
    plasma-workspace plasma-desktop kwin plasma-login-manager kscreenlocker >/dev/null
}

echo "======== the package lists ========"
# The image installs common.txt and fedora.txt with --skip-unavailable, so a name the repos
# don't have (a typo, or a package Fedora dropped) shows up here as not installed.
unavailable=""
for pkg in $(list common.txt) $(list fedora.txt); do
  [ "$pkg" = texlive-scheme-full ] && continue # left out of the image, being only big
  installed "$pkg" || unavailable="$unavailable $pkg"
done
[ -z "$unavailable" ] || echo "  not in Fedora's repos or the COPRs:$unavailable"
check "every package in common.txt and fedora.txt is available" '[ -z "$unavailable" ]'
# Each app in flathub.txt is on Flathub, for this machine's architecture.
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flathub_apps="$(flatpak remote-ls flathub --app --columns=application)"
notonflathub=""
for app in $(list flathub.txt); do grep -qx "$app" <<<"$flathub_apps" || notonflathub="$notonflathub $app"; done
[ -z "$notonflathub" ] || echo "  not on Flathub:$notonflathub"
check "every app in flathub.txt is on Flathub" '[ -n "$flathub_apps" ] && [ -z "$notonflathub" ]'

echo
echo "======== starting point: Fedora KDE ========"
check "Plasma's login screen is the display manager" '[ "$(display_manager)" = plasmalogin ]'

install_both "from Fedora KDE"
both_installed
check "the login screen changes at the next boot" '[ -n "$GREETER_CHANGED" ]'

before="$(rpm -qa | sort)"
install_both "again"
check "a second run changes nothing" '[ "$(rpm -qa | sort)" = "$before" ] && [ -z "$GREETER_CHANGED" ]'

hyprland_alone --offline
check "KDE's removal is stored for the next boot" '[ -e "$DNF_OFFLINE_STATE" ] && installed plasma-workspace'
install_both "with KDE's removal stored"
check "the stored removal is dropped" '[ ! -e "$DNF_OFFLINE_STATE" ]'
both_installed

hyprland_alone
check "Plasma removed" '! installed plasma-workspace'
install_both "from Hyprland alone"
both_installed
check "greetd stays, so the login screen doesn't change" '[ -z "$GREETER_CHANGED" ]'

echo
echo "======== removing fedora-remove.txt ========"
dnf_remove "$DOTFILES_DIR/packages/fedora-remove.txt" >/dev/null
leftover=""
for pkg in $(list fedora-remove.txt); do rpm -q "$pkg" >/dev/null 2>&1 && leftover="$leftover $pkg"; done
check "fedora-remove.txt's packages removed" '[ -z "$leftover" ]'
both_installed

echo
if [ "$fails" -eq 0 ]; then echo "ALL PASSED"; else echo "$fails FAILED"; fi
exit "$fails"
