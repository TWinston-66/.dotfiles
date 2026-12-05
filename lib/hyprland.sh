#!/usr/bin/env bash

set -euo pipefail

# Hyprland's settings beyond the stowed configs in the hyprland package: the theme for GTK
# and Qt apps, the KDE apps' settings, and a check of the config by Hyprland itself.
hyprland_setup() {
  log_step "Applying Hyprland settings"

  ### GTK ###
  # Dark, with the Gruvbox Plus icons and Breeze's cursor, as on KDE.
  gsettings set org.gnome.desktop.interface color-scheme prefer-dark
  gsettings set org.gnome.desktop.interface icon-theme Gruvbox-Plus-Dark
  gsettings set org.gnome.desktop.interface cursor-theme breeze_cursors

  ### QT ###
  # Breeze in the Gruvbox palette the hyprland package stows into qt6ct/colors, with the
  # Gruvbox Plus icons. Written here rather than stowed, for the palette's full path, which
  # qt6ct needs; qt6ct's own window saves over it.
  mkdir -p "$HOME/.config/qt6ct"
  cat >"$HOME/.config/qt6ct/qt6ct.conf" <<CONF
[Appearance]
color_scheme_path=$HOME/.config/qt6ct/colors/gruvbox-material.conf
custom_palette=true
icon_theme=Gruvbox-Plus-Dark
standard_dialogs=default
style=Breeze

[Fonts]
fixed="Noto Sans Mono,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
general="Noto Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
CONF

  ### KDE APPS ###
  kde_apps_setup

  ### CONFIG CHECK ###
  # Hyprland reads hyprland.lua on its own, so a mistake shows up only at login. It's
  # reported here instead.
  local output
  if output="$(Hyprland --verify-config 2>&1)"; then
    log_info "Hyprland's config checks out"
  else
    log_err "Hyprland reports problems with its config:"
    local line
    while IFS= read -r line; do log_info "$line"; done <<<"$output"
  fi
}
