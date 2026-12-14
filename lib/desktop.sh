#!/usr/bin/env bash

set -euo pipefail

# Fedora's desktops: KDE Plasma and Hyprland, both installed, with greetd's tuigreet as the
# login screen, which lists both sessions and remembers the one last picked. Fedora KDE is
# what a machine starts as; a machine an earlier setup left with Hyprland alone gets Plasma
# back.

HYPRLAND_COPR=nett00n/hyprland
DNF_OFFLINE_STATE=/usr/lib/sysimage/libdnf5/offline/offline-transaction-state.toml

# Plasma, if it's missing, with Fedora KDE's identity, then Hyprland and greetd. Runs before fedora-remove.txt, so the
# KDE apps it names stay gone after Plasma is put back. Sets GREETER_CHANGED when greetd
# takes over the login screen, which happens at the next boot.
desktops_install() {
  # Plasma's removal, stored for a reboot that hasn't happened yet by an earlier setup that
  # kept one desktop at a time.
  local stored
  stored="$(sed -n 's/^cmd_line = //p' "$DNF_OFFLINE_STATE" 2>/dev/null || true)"
  if [[ "$stored" == *remove* && "$stored" == *--offline* && "$stored" == *plasma-workspace* ]]; then
    log_step "Dropping the stored offline transaction, which would remove KDE"
    sudo dnf offline clean
  fi
  kde_identity_restore
  if ! rpm -q plasma-workspace >/dev/null 2>&1; then
    log_step "Installing KDE Plasma"
    sudo dnf group install -y kde-desktop kde-apps kde-media
  fi

  enable_copr "$HYPRLAND_COPR"
  dnf_install "$DOTFILES_DIR/packages/fedora-hyprland.txt"
  greetd_setup
  greetd_enable
}

# The KDE identity package back in place of the basic one, which an earlier setup swapped in
# to make Plasma removable (Fedora's is fedora-release-identity-kde-desktop; Asahi has its
# own), whether or not Plasma went. Plasma itself comes back through the KDE groups (not
# KDE PIM, which fedora-remove.txt removes anyway).
kde_identity_restore() {
  local basic prefix identity=""

  basic="$(rpm -qa --qf '%{NAME}\n' '*-release-identity-basic' | head -n 1)"
  [ -n "$basic" ] || return 0
  prefix="${basic%basic}"
  for identity in "${prefix}kde-desktop" "${prefix}kde"; do
    dnf repoquery -q --qf '%{name}\n' "$identity" 2>/dev/null | grep -qx "$identity" && break
    identity=""
  done
  if [ -n "$identity" ]; then
    log_step "Swapping $basic back for $identity"
    sudo dnf swap -y "$basic" "$identity"
  fi
}

# greetd as display-manager.service from the next boot, in place of whatever has it (Plasma's
# login screen on Fedora KDE, or put back by installing Plasma). Enabled with --force, which
# takes over the display-manager.service link. Neither is stopped or started, since that
# would end the running session. Plasma's login screen stays installed, only disabled.
greetd_enable() {
  local current
  current="$(basename "$(readlink /etc/systemd/system/display-manager.service 2>/dev/null)" .service)"
  [ "$current" = greetd ] && return
  log_step "Making greetd the login screen from the next boot${current:+, in place of $current}"
  if [ -n "$current" ]; then sudo systemctl disable "$current" 2>/dev/null || true; fi
  sudo systemctl enable --force greetd
  GREETER_CHANGED=1
}

# GTK apps on either desktop in adw-gtk3, dark, coloured Gruvbox Material by the gtk.css the
# fedora package stows (which libadwaita apps read too), with the Gruvbox Plus icons and the
# Gruvbox Capitaine cursor. Teal is the system accent nearest its blue, for apps that don't
# read gtk.css.
gtk_setup() {
  log_step "Applying the GTK theme"
  # Plasma's GTK module (gtkconfig, in kded6) would set Breeze over these whenever Plasma's
  # colours, icons or cursor change, and save its own settings.ini and gtk.css over the
  # stowed links. It's turned off before Plasma's first login (in kded5rc, which kded6 still
  # reads) and unloaded from a kded6 already running it.
  kwriteconfig6 --file kded5rc --group Module-gtkconfig --key autoload --type bool false
  busctl --user call org.kde.kded6 /kded org.kde.kded6 unloadModule s gtkconfig >/dev/null 2>&1 || true

  gsettings set org.gnome.desktop.interface gtk-theme adw-gtk3-dark
  gsettings set org.gnome.desktop.interface accent-color teal
  gsettings set org.gnome.desktop.interface color-scheme prefer-dark
  gsettings set org.gnome.desktop.interface icon-theme Gruvbox-Plus-Dark
  gsettings set org.gnome.desktop.interface cursor-theme "Capitaine Cursors (Gruvbox)"

  # Flatpak apps see gtk-4.0/gtk.css only when let in, both to the folder and to the repo
  # its stowed link points into.
  flatpak override --user \
    --filesystem=xdg-config/gtk-4.0:ro \
    --filesystem="$DOTFILES_DIR/fedora/.config/gtk-4.0:ro"
}

# greetd runs tuigreet, which lists the installed sessions, remembers the last user and
# their session, and shows the time, in Gruvbox Material through greetd/tuigreet-gruvbox
# (which sets the console's palette first). Fedora's tuigreet remembers them in greetd's own
# /var/lib/greetd, which its package sets up, labels and owns. The launcher goes in
# /usr/local/bin, labelled for running, where greetd under SELinux may run it. Each file is
# written only when it differs.
greetd_setup() {
  local config launcher=/usr/local/bin/tuigreet-gruvbox
  if ! rpm -q greetd tuigreet >/dev/null 2>&1; then
    log_step "Installing greetd and tuigreet"
    sudo dnf install -y greetd tuigreet
  fi

  if ! cmp -s "$DOTFILES_DIR/greetd/tuigreet-gruvbox" "$launcher"; then
    log_step "Installing tuigreet's Gruvbox launcher"
    sudo install -m 755 "$DOTFILES_DIR/greetd/tuigreet-gruvbox" "$launcher"
    sudo restorecon "$launcher" 2>/dev/null || true
  fi

  config="$(cat <<EOT
[terminal]
vt = 1

[default_session]
command = "$launcher"
user = "greetd"
EOT
)"

  if [ "$(cat /etc/greetd/config.toml 2>/dev/null)" != "$config" ]; then
    log_step "Setting greetd to run tuigreet"
    sudo tee /etc/greetd/config.toml >/dev/null <<<"$config"
  fi

  if [ -n "${DOTFILES_ASAHI:-}" ]; then console_font ter-v28n terminus-fonts-console; fi
}

# The console's font, which tuigreet draws in, for the MacBook's panel. The kernel's 8x16
# fills its 3024x1890 at 378 columns, much smaller than on the x86 laptop (1920x1200,
# about 143 dpi). Terminus at 28 pixels high (14x28) is about as tall there as 16 is on the
# x86, at 216 columns. systemd-vconsole-setup sets it on each console from the next boot.
console_font() {
  local font="$1" package="$2"
  if ! rpm -q "$package" >/dev/null 2>&1; then
    log_step "Installing $package"
    sudo dnf install -y "$package"
  fi
  grep -qx "FONT=$font" /etc/vconsole.conf 2>/dev/null && return
  log_step "Setting the console's font to $font"
  if grep -q '^FONT=' /etc/vconsole.conf 2>/dev/null; then
    sudo sed -i "s/^FONT=.*/FONT=$font/" /etc/vconsole.conf
  else
    echo "FONT=$font" | sudo tee -a /etc/vconsole.conf >/dev/null
  fi
}

# Apps kept off app launchers (KDE's and fuzzel) though installed: what TeX Live brings
# (Asymptote, TikZiT, MuPDF), what tells you itself when it's needed (crash reports, SELinux
# alerts), what's set once or by this setup (input methods, Tor Browser's downloader, qt6ct),
# and LibreOffice's Math and Draw. Each gets a copy of its entry in ~/.local/share/applications,
# which comes first, marked NoDisplay, so it still opens its files; rewritten when the app's
# own entry changes, and dropped once the app is gone.
LAUNCHER_HIDDEN=(
  io.github.vectorgraphics.asymptote tikzit mupdf-gl
  org.freedesktop.GnomeAbrt setroubleshoot
  im-chooser org.torproject.torbrowser-launcher.settings qt6ct
  libreoffice-math libreoffice-draw
)

launcher_hide() {
  local dir="$HOME/.local/share/applications" id src dest entry hidden=()
  mkdir -p "$dir"
  for id in "${LAUNCHER_HIDDEN[@]}"; do
    src="/usr/share/applications/$id.desktop"
    dest="$dir/$id.desktop"
    if [ ! -f "$src" ]; then
      rm -f "$dest"
      continue
    fi
    # NoDisplay in the [Desktop Entry] group, ahead of any action groups.
    entry="$(sed '/^NoDisplay=/d; 0,/^\[Desktop Entry\]$/s//[Desktop Entry]\nNoDisplay=true/' "$src")"
    if [ "$(cat "$dest" 2>/dev/null)" != "$entry" ]; then
      printf '%s\n' "$entry" >"$dest"
      hidden+=("$id")
    fi
  done
  if [ "${#hidden[@]}" -gt 0 ]; then
    log_info "Kept off app launchers: ${hidden[*]}"
  else
    log_info "Apps kept off launchers already hidden"
  fi
}
