#!/usr/bin/env bash

set -euo pipefail

# Hyprland's settings beyond the stowed configs in the hyprland package: the theme for GTK
# and Qt apps, the KDE apps' settings, and a check of the config by Hyprland itself.
hyprland_setup() {
  log_step "Applying Hyprland settings"

  ### GTK ###
  # adw-gtk3, dark, with the Gruvbox Plus icons and the Gruvbox Capitaine cursor. The
  # Gruvbox colours come from the gtk.css the hyprland package stows, which libadwaita
  # apps read too; teal is the system accent nearest its blue, for apps that don't.
  gsettings set org.gnome.desktop.interface gtk-theme adw-gtk3-dark
  gsettings set org.gnome.desktop.interface accent-color teal
  gsettings set org.gnome.desktop.interface color-scheme prefer-dark
  gsettings set org.gnome.desktop.interface icon-theme Gruvbox-Plus-Dark
  gsettings set org.gnome.desktop.interface cursor-theme "Capitaine Cursors (Gruvbox)"

  # Flatpak apps see gtk-4.0/gtk.css only when let in, both to the folder and to the repo
  # its stowed link points into.
  flatpak override --user \
    --filesystem=xdg-config/gtk-4.0:ro \
    --filesystem="$DOTFILES_DIR/hyprland/.config/gtk-4.0:ro"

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

  ### LAUNCHER ICONS ###
  launcher_icons_setup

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
    log_lines <<<"$output"
  fi
}

# fuzzel draws icons at its font's size, about 24px, where Gruvbox Plus has only monochrome
# app icons; its full-colour ones start at 32px. Gruvbox-Plus-Dark-Colour, fuzzel's icon
# theme, offers those at every size, falling back to Gruvbox Plus. fuzzel looks only among
# app icons, so the device icons (Tailscale's launcher uses network-vpn) count as apps
# here, and apps Gruvbox Plus has no icon for borrow a fitting one under their own name.
launcher_icons_setup() {
  local gruvbox="$HOME/.local/share/icons/Gruvbox-Plus-Dark"
  local theme="$HOME/.local/share/icons/Gruvbox-Plus-Dark-Colour"
  if [ ! -d "$gruvbox" ]; then
    log_info "Gruvbox Plus icons not installed; the launcher keeps the default icons"
    return 0
  fi
  mkdir -p "$theme/aliases"
  ln -sfn ../Gruvbox-Plus-Dark/apps/scalable "$theme/apps"
  ln -sfn ../Gruvbox-Plus-Dark/devices/scalable "$theme/devices"
  local pair
  for pair in asy:applications-graphics tikzit:qtikz me.kavishdevar.librepods:bluetooth; do
    ln -sfn "../../Gruvbox-Plus-Dark/apps/scalable/${pair#*:}.svg" "$theme/aliases/${pair%%:*}.svg"
  done
  cat >"$theme/index.theme" <<'THEME'
[Icon Theme]
Name=Gruvbox Plus Dark (colour)
Comment=Gruvbox Plus Dark's full-colour app icons at every size, for fuzzel
Inherits=Gruvbox-Plus-Dark,breeze-dark,hicolor
Directories=apps,devices,aliases

[apps]
Context=Applications
Size=256
MinSize=8
MaxSize=512
Type=Scalable

[devices]
Context=Applications
Size=256
MinSize=8
MaxSize=512
Type=Scalable

[aliases]
Context=Applications
Size=256
MinSize=8
MaxSize=512
Type=Scalable
THEME
}
