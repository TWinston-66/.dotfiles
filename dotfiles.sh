#!/usr/bin/env bash

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DOTFILES_DIR

source "$DOTFILES_DIR/lib/log.sh"
source "$DOTFILES_DIR/lib/dnf.sh"
source "$DOTFILES_DIR/lib/desktop.sh"
source "$DOTFILES_DIR/lib/flatpak.sh"
source "$DOTFILES_DIR/lib/kde.sh"
source "$DOTFILES_DIR/lib/udev.sh"
source "$DOTFILES_DIR/lib/homebrew.sh"
source "$DOTFILES_DIR/lib/hyprland.sh"
source "$DOTFILES_DIR/lib/packages.sh"
source "$DOTFILES_DIR/lib/shell.sh"
source "$DOTFILES_DIR/lib/ssh.sh"
source "$DOTFILES_DIR/lib/stow.sh"
source "$DOTFILES_DIR/lib/upstream.sh"

main() {
  detect_os
  log_title "dotfiles"

  case "$DOTFILES_OS" in
  macos) setup_macos ;;
  fedora) setup_fedora ;;
  esac
}

# Apple Silicon macOS or Fedora, from uname and /etc/os-release (read in a subshell so its
# variables stay out of this one). Fedora Asahi Linux has an ID of its own, with fedora in
# ID_LIKE, and is set up as Fedora, plus the asahi package (DOTFILES_ASAHI).
detect_os() {
  local ids
  ids=" $( (. /etc/os-release && echo "${ID:-} ${ID_LIKE:-}") 2>/dev/null) "
  if [ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ]; then
    DOTFILES_OS=macos
  elif [ "$(uname -s)" = Linux ] && case "$ids" in *" fedora "* | " fedora-asahi-"*) true ;; *) false ;; esac; then
    DOTFILES_OS=fedora
    case "$ids" in *" fedora-asahi-"*) DOTFILES_ASAHI=1 ;; esac
  else
    echo "Unsupported platform: $(uname -s) $(uname -m) (Apple Silicon macOS or Fedora only)" >&2
    exit 1
  fi
  export DOTFILES_OS DOTFILES_ASAHI="${DOTFILES_ASAHI:-}"
}

setup_macos() {
  sudo_keepalive
  install_xcode_clt

  install_packages
  install_ssh_key
  stow_packages

  install_tpm
  set_default_shell
  macos_setup

  log_title "Done"
  log_ok "Machine configured. Follow steps below."
  log_info "1. Open Tailscale from the menu bar and sign in"
}

setup_fedora() {
  choose_desktop
  enable_copr atim/gping
  enable_copr scottames/ghostty
  dnf_upgrade
  dnf_install "$DOTFILES_DIR/packages/common.txt"
  dnf_install "$DOTFILES_DIR/packages/fedora.txt"
  desktop_switch
  dnf_remove "$DOTFILES_DIR/packages/fedora-remove.txt"
  enable_service tailscaled
  install_udev_rules
  flathub_install "$DOTFILES_DIR/packages/flathub.txt"
  flatpak_update
  install_starship
  install_go_tools
  install_zed
  install_nerd_symbols
  install_gruvbox_icons
  install_claude_code
  install_pi
  install_criterion
  install_credentialsd
  install_librepods
  install_awww
  install_capitaine_cursors
  bluez_experimental
  desktop_finish
  install_ssh_key
  stow_packages
  launcher_hide
  tailscale_setup
  solaar_setup

  install_tpm
  set_default_shell
  if [ "$DOTFILES_DESKTOP" = hyprland ]; then
    hyprland_setup
  elif [ -n "${DESKTOP_REBOOT:-}" ]; then
    # Plasma is back, but this runs in Hyprland: its settings wait for a Plasma session.
    KDE_SETUP_PENDING=1
  else
    kde_setup
  fi

  log_title "Done"
  log_ok "Machine configured. Follow steps below."
  log_info "1. Log out and back in for zsh to become your shell"
  log_info "2. Sign in to Tailscale: sudo tailscale up"
  # dnf drops KDE's stored removal if anything changed the packages since it was stored.
  if [ "${DESKTOP_REBOOT:-}" = offline ] && ! kde_removal_stored; then
    log_err "KDE's stored removal went out of date; run ~/.dotfiles/dotfiles.sh again"
    DESKTOP_REBOOT=""
  fi
  case "${DESKTOP_REBOOT:-}" in
  offline)
    log_info "3. Reboot with sudo dnf offline reboot: KDE is removed during it, then"
    log_info "   tuigreet logs you in to Hyprland"
    ;;
  plain)
    log_info "3. Reboot into KDE, then run ~/.dotfiles/dotfiles.sh again to apply its settings"
    ;;
  *)
    if [ "${KDE_SETUP_PENDING:-0}" -eq 1 ]; then
      log_info "3. Reboot, then run ~/.dotfiles/dotfiles.sh again to apply the KDE settings"
    fi
    ;;
  esac
}

install_xcode_clt() {
  if ! xcode-select -p >/dev/null 2>&1; then
    log_step "Installing Xcode Command Line Tools"
    xcode-select --install
    log_info "Finish GUI installer, then re-run script."
    exit 1
  fi
}

# Routes other machines advertise (subnet routers), which Linux leaves off by default and
# macOS's app takes, and Tailscale's tray icon, started at login by the user unit the
# package ships. The tray runs as this user, so this user is made Tailscale's operator,
# which lets it connect and change settings without sudo. The routes and operator are
# saved in tailscaled's prefs, so they hold through the sign-in after. It comes after
# stow_packages, which links the tray's drop-in for the desktop, so systemd reloads first.
tailscale_setup() {
  log_step "Setting up Tailscale"
  sudo tailscale set --accept-routes --operator="$USER"
  systemctl --user daemon-reload
  systemctl --user enable --now tailscale-systray
}

# The MX Master's Back and Forward buttons go to Solaar instead of acting as themselves, so
# the rules stowed for it (fedora/.config/solaar/rules.yaml) turn them into the volume keys.
# Solaar keeps the setting in its config and puts it back whenever the mouse connects. A
# Solaar already running would put back its own copy instead, so it's stopped first and
# started again.
solaar_setup() {
  local running=0 button
  if pgrep -x solaar >/dev/null; then
    running=1
    pkill -x solaar
    sleep 1
  fi
  log_step "Sending the mouse's Back and Forward buttons to Solaar"
  for button in "Back Button" "Forward Button"; do
    if ! solaar config "MX Master 3" divert-keys "$button" Diverted >/dev/null 2>&1; then
      log_info "The MX Master 3 isn't connected, so its buttons stay as they are"
      break
    fi
  done
  if [ "$running" -eq 1 ]; then setsid -f solaar --window=hide >/dev/null 2>&1; fi
}

sudo_keepalive() {
  sudo -v
  while true; do
    sleep 120
    kill -0 "$$" 2>/dev/null || exit
    sudo -n true
  done 2>/dev/null &
}

macos_setup() {
  log_step "Applying macOS defaults"
  bash "$DOTFILES_DIR/lib/defaults.sh"

  log_step "Applying display arrangement"
  bash "$DOTFILES_DIR/lib/displays.sh"

  log_step "Setting up Touch ID for sudo"
  sudo -v
  bash "$DOTFILES_DIR/lib/touch-sudo.sh"
}

main "$@"
