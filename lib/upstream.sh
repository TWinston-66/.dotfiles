#!/usr/bin/env bash

set -euo pipefail

# Tools Fedora doesn't package, from their own installers. Each is installed only when
# missing; re-running its installer by hand updates it.

FEDORA_GO_TOOLS=(
  github.com/jesseduffield/lazygit
  github.com/jesseduffield/lazydocker
  github.com/joshmedeski/sesh/v2
  github.com/arl/gitmux
  github.com/Achno/gowall # recolours Hyprland's wallpapers to Gruvbox
)

enable_copr() {
  local repo="$1"
  if [ -e "/etc/yum.repos.d/_copr:copr.fedorainfracloud.org:${repo%/*}:${repo#*/}.repo" ]; then
    return
  fi
  log_step "Enabling COPR $repo"
  sudo dnf copr enable -y "$repo"
}

install_starship() {
  if command -v starship >/dev/null 2>&1 || [ -x "$HOME/.local/bin/starship" ]; then
    log_info "starship already installed"
    return
  fi
  log_step "Installing starship"
  # The installer won't create its bin dir, and on a fresh system nothing has yet.
  mkdir -p "$HOME/.local/bin"
  # The installer ends with setup instructions for every shell; .zshrc already does that.
  curl -fsSL https://starship.rs/install.sh | sh -s -- --yes --bin-dir "$HOME/.local/bin" >/dev/null
}

# Built with go install straight into ~/.local/bin, which .zshrc puts on PATH.
install_go_tools() {
  local module name
  mkdir -p "$HOME/.local/bin"
  for module in "${FEDORA_GO_TOOLS[@]}"; do
    name="${module%/v[0-9]*}"
    name="${name##*/}"
    if [ -x "$HOME/.local/bin/$name" ]; then
      log_info "$name already installed"
      continue
    fi
    run_step "Building $name" env GOBIN="$HOME/.local/bin" go install "$module@latest"
  done
}

install_zed() {
  if [ -x "$HOME/.local/bin/zed" ]; then
    log_info "Zed already installed"
    return
  fi
  log_step "Installing Zed"
  # Zed updates itself from here on; its installer's PATH advice is already in .zshrc.
  curl -fsSL https://zed.dev/install.sh | sh >/dev/null
}

# The ArtCraft Launcher, which installs and updates the *craft apps, from the RPM on its
# latest GitHub release, checked against the release's checksums. It updates itself from
# here on. The Flatpak counts as installed too, so a machine that has it doesn't get both.
install_artcraft_launcher() {
  local repo="https://github.com/storytold/craft-launcher/releases" tag rpm tmp

  if rpm -q artcraft-launcher >/dev/null 2>&1 ||
    flatpak info ai.storyteller.artcraft-launcher >/dev/null 2>&1; then
    log_info "ArtCraft Launcher already installed"
    return
  fi

  log_step "Installing ArtCraft Launcher"
  # The latest release redirects to its tag, which the RPM's name has in it.
  tag="$(curl -fsSL -o /dev/null -w '%{url_effective}' "$repo/latest")"
  tag="${tag##*/}"
  rpm="artcraft-launcher-${tag#v}-linux-$(uname -m).rpm"
  tmp="$(mktemp -d)"
  curl -fsSL -o "$tmp/$rpm" "$repo/download/$tag/$rpm"
  curl -fsSL -o "$tmp/SHA256SUMS.txt" "$repo/download/$tag/SHA256SUMS.txt"
  (cd "$tmp" && sha256sum --check --ignore-missing --quiet SHA256SUMS.txt)
  sudo dnf install -y "$tmp/$rpm"
  rm -rf "$tmp"
}

# Icons in Zed's terminal, which falls back to this font (settings.json). Ghostty has its own.
install_nerd_symbols() {
  local dir="$HOME/.local/share/fonts/NerdFontsSymbolsOnly"
  if [ -f "$dir/SymbolsNerdFontMono-Regular.ttf" ]; then
    log_info "Symbols Nerd Font already installed"
    return
  fi
  log_step "Installing Symbols Nerd Font"
  mkdir -p "$dir"
  curl -fsSL https://github.com/ryanoasis/nerd-fonts/releases/latest/download/NerdFontsSymbolsOnly.tar.xz |
    tar -xJ -C "$dir"
  fc-cache -f "$dir" >/dev/null
}

GRUVBOX_ICONS_VERSION=6.6.0

# The Gruvbox Plus icons for KDE, dark set only, from their GitHub release into
# ~/.local/share/icons; kde.sh applies them. Folders keep the pack's default colour.
# Installed again only when GRUVBOX_ICONS_VERSION changes, which a marker file records.
install_gruvbox_icons() {
  local dir="$HOME/.local/share/icons/Gruvbox-Plus-Dark" tmp

  if [ "$(cat "$dir/.version" 2>/dev/null)" = "$GRUVBOX_ICONS_VERSION" ]; then
    log_info "Gruvbox Plus icons already installed"
    return
  fi

  log_step "Installing Gruvbox Plus icons $GRUVBOX_ICONS_VERSION"
  tmp="$(mktemp -d)"
  curl -fsSL -o "$tmp/icons.zip" \
    "https://github.com/SylEleuth/gruvbox-plus-icon-pack/releases/download/v$GRUVBOX_ICONS_VERSION/gruvbox-plus-icon-pack-$GRUVBOX_ICONS_VERSION.zip"
  unzip -q "$tmp/icons.zip" 'Gruvbox-Plus-Dark/*' -d "$tmp"
  rm -rf "$dir"
  mkdir -p "${dir%/*}"
  mv "$tmp/Gruvbox-Plus-Dark" "$dir"
  echo "$GRUVBOX_ICONS_VERSION" >"$dir/.version"
  rm -rf "$tmp"
}

CRITERION_VERSION=2.5.0

# Criterion, the C test library, from its prebuilt Linux release into /usr/local, where its
# pkg-config file expects it. It needs only glibc. Fedora's loader doesn't look in
# /usr/local/lib, so that is added. Installed again only when CRITERION_VERSION changes.
install_criterion() {
  local tmp

  if grep -qx "Version: $CRITERION_VERSION" /usr/local/lib/pkgconfig/criterion.pc 2>/dev/null; then
    log_info "Criterion already installed"
    return
  fi
  if [ "$(uname -m)" != x86_64 ]; then
    log_info "Criterion's release is x86_64 only; skipping it on $(uname -m)"
    return
  fi

  log_step "Installing Criterion $CRITERION_VERSION"
  tmp="$(mktemp -d)"
  curl -fsSL "https://github.com/Snaipe/Criterion/releases/download/v$CRITERION_VERSION/criterion-$CRITERION_VERSION-linux-x86_64.tar.xz" |
    tar -xJ -C "$tmp" --strip-components=1
  sudo mkdir -p /usr/local/include /usr/local/lib
  sudo cp -R "$tmp/include/." /usr/local/include/
  sudo cp -R "$tmp/lib/." /usr/local/lib/
  rm -rf "$tmp"

  echo /usr/local/lib | sudo tee /etc/ld.so.conf.d/usr-local.conf >/dev/null
  sudo ldconfig
}

CREDENTIALSD_VERSION=0.3.1
CREDENTIALSD_RPM_VERSION=0.3.1.0-1.1
# The version inside those RPMs, which rpm -q matches against.
CREDENTIALSD_PKG_VERSION=0.3.1~0-1.1
CREDENTIALSD_XPI_VERSION=0.2.0
CREDENTIALSD_XPI_ID=credentialsd-helper@iinuwa.xyz
CREDENTIALSD_PORTAL_VERSION=1.22.1-14.1

# credentialsd, passkeys and security keys for Firefox, from its GitHub release: the service,
# its UI and the native-messaging host as RPMs (dnf pulls in their Fedora dependencies), and
# the signed add-on, which a Firefox policy installs into every profile. Since 0.3 the add-on
# reaches credentialsd through xdg-desktop-portal's experimental Credential portal, which
# Fedora's portal lacks, so the release's patched portal replaces it, which dnf allows only
# with --allow-vendor-change since it comes from openSUSE's build service; it turns the portal on
# with a systemd drop-in of its own. A Fedora update to the portal undoes that until the
# next run, which puts it back, as a downgrade if need be. Firefox reads
# /etc/firefox/policies in place of the policies it ships with, so those are carried over.
# Installed again only when the versions change.
install_credentialsd() {
  local base="https://github.com/linux-credentials/credentialsd/releases/download/v$CREDENTIALSD_VERSION"
  local arch xpi="/usr/local/share/credentialsd/credentialsd-helper-$CREDENTIALSD_XPI_VERSION.xpi"
  local policies=/etc/firefox/policies/policies.json shipped=/usr/lib64/firefox/distribution/policies.json
  local seed tmp portal

  arch="$(uname -m)"

  if rpm -q "credentialsd-$CREDENTIALSD_PKG_VERSION" "credentialsd-ui-$CREDENTIALSD_PKG_VERSION" \
    "credentialsd-webextension-$CREDENTIALSD_PKG_VERSION" >/dev/null 2>&1; then
    log_info "credentialsd already installed"
  else
    log_step "Installing credentialsd $CREDENTIALSD_VERSION"
    sudo dnf install -y \
      "$base/credentialsd-$CREDENTIALSD_RPM_VERSION.$arch.rpm" \
      "$base/credentialsd-ui-$CREDENTIALSD_RPM_VERSION.$arch.rpm" \
      "$base/credentialsd-webextension-$CREDENTIALSD_RPM_VERSION.noarch.rpm"
  fi

  if rpm -q "xdg-desktop-portal-$CREDENTIALSD_PORTAL_VERSION" >/dev/null 2>&1; then
    log_info "credentialsd's xdg-desktop-portal already installed"
  else
    log_step "Installing credentialsd's xdg-desktop-portal $CREDENTIALSD_PORTAL_VERSION"
    # Downloaded by curl rather than handed to dnf as a URL: on Fedora Asahi, dnf's own
    # download of it left something in its command-line cache that wasn't an RPM.
    tmp="$(mktemp -d)"
    portal="$tmp/xdg-desktop-portal-$CREDENTIALSD_PORTAL_VERSION.$arch.rpm"
    curl -fsSL -o "$portal" "$base/${portal##*/}"
    sudo dnf install -y --allow-vendor-change "$portal"
    if ! rpm -q "xdg-desktop-portal-$CREDENTIALSD_PORTAL_VERSION" >/dev/null 2>&1; then
      sudo dnf downgrade -y --allow-vendor-change "$portal"
    fi
    rm -rf "$tmp"
    # The running portal is restarted onto the new one, with its drop-in.
    systemctl --user daemon-reload || true
    systemctl --user try-restart xdg-desktop-portal.service || true
  fi

  if [ -f "$xpi" ] && jq -e --arg id "$CREDENTIALSD_XPI_ID" --arg url "file://$xpi" \
    '.policies.ExtensionSettings[$id].install_url == $url' "$policies" >/dev/null 2>&1; then
    log_info "credentialsd Firefox add-on already installed"
    return
  fi

  log_step "Installing credentialsd Firefox add-on $CREDENTIALSD_XPI_VERSION"
  sudo mkdir -p "${xpi%/*}" "${policies%/*}"
  sudo curl -fsSL -o "$xpi" "$base/$CREDENTIALSD_XPI_ID-$CREDENTIALSD_XPI_VERSION.xpi"

  if [ -f "$policies" ]; then
    seed="$policies"
  elif [ -f "$shipped" ]; then
    seed="$shipped"
  else
    seed=/dev/null
  fi
  tmp="$(mktemp)"
  jq -s --arg id "$CREDENTIALSD_XPI_ID" --arg url "file://$xpi" \
    '(.[0] // {}) | .policies.ExtensionSettings[$id] = {installation_mode: "force_installed", install_url: $url}' \
    "$seed" >"$tmp"
  sudo install -m 644 "$tmp" "$policies"
  rm -f "$tmp"
}

LIBREPODS_REV=672e65ad36eebf21ff1c1a508066f9197ee56d17

# LibrePods, AirPods' listening modes, ear detection and battery, from its Linux rewrite
# (the linux/rust branch, well ahead of its only Linux release) built with cargo into
# ~/.local/bin, with its launcher and icon, and started at login minimized to the tray.
# The desktop files name the binary by path, since the Plasma session's PATH may not
# have ~/.local/bin. Built again only when LIBREPODS_REV changes, which cargo's list of
# what it installed records.
install_librepods() {
  local assets="https://raw.githubusercontent.com/librepods-org/librepods/$LIBREPODS_REV/linux-rust/assets"
  local bin="$HOME/.local/bin/librepods" id=me.kavishdevar.librepods
  local launcher="$HOME/.local/share/applications/$id.desktop"

  if cargo install --list --root "$HOME/.local" 2>/dev/null | grep -qF "$LIBREPODS_REV"; then
    log_info "LibrePods already installed"
    return
  fi

  run_step "Building LibrePods" cargo install --locked --force --root "$HOME/.local" \
    --git https://github.com/librepods-org/librepods --rev "$LIBREPODS_REV" librepods

  mkdir -p "${launcher%/*}" "$HOME/.local/share/icons/hicolor/256x256/apps" "$HOME/.config/autostart"
  curl -fsSL -o "$HOME/.local/share/icons/hicolor/256x256/apps/$id.png" "$assets/icon.png"
  curl -fsSL "$assets/$id.desktop" | sed "s|^Exec=.*|Exec=$bin|" >"$launcher"
  sed "s|^Exec=.*|Exec=$bin --start-minimized|" "$launcher" >"$HOME/.config/autostart/$id.desktop"
}

CAPITAINE_CURSORS_RELEASE=r5

# Capitaine Cursors in Gruvbox (dark, and its cream White sibling), by Gruvbox Material's
# author, from the GitHub release into ~/.local/share/icons, the cursor on both desktops
# (hyprland.lua, kde.sh and gtk_setup name the dark one). Installed again only when
# CAPITAINE_CURSORS_RELEASE changes, which a marker file records.
install_capitaine_cursors() {
  local icons="$HOME/.local/share/icons" theme tmp
  if [ "$(cat "$icons/Capitaine Cursors (Gruvbox)/.version" 2>/dev/null)" = "$CAPITAINE_CURSORS_RELEASE" ]; then
    log_info "Capitaine Cursors already installed"
  else
    log_step "Installing Capitaine Cursors (Gruvbox) $CAPITAINE_CURSORS_RELEASE"
    tmp="$(mktemp -d)"
    curl -fsSL -o "$tmp/cursors.zip" \
      "https://github.com/sainnhe/capitaine-cursors/releases/download/$CAPITAINE_CURSORS_RELEASE/Linux.zip"
    mkdir -p "$icons"
    for theme in "Capitaine Cursors (Gruvbox)" "Capitaine Cursors (Gruvbox) - White"; do
      unzip -q "$tmp/cursors.zip" "$theme/*" -d "$tmp"
      rm -rf "${icons:?}/$theme"
      mv "$tmp/$theme" "$icons/$theme"
    done
    echo "$CAPITAINE_CURSORS_RELEASE" >"$icons/Capitaine Cursors (Gruvbox)/.version"
    rm -rf "$tmp"
  fi

  # Linked into ~/.icons too, where Plasma and KWin look for cursors (through libXcursor's
  # path, which leaves out ~/.local/share/icons, where Hyprland and GTK look).
  mkdir -p "$HOME/.icons"
  for theme in "Capitaine Cursors (Gruvbox)" "Capitaine Cursors (Gruvbox) - White"; do
    ln -sfn "$icons/$theme" "$HOME/.icons/$theme"
  done
}

AWWW_TAG=v0.12.1

# awww, Hyprland's wallpaper (formerly swww), which fades and grows one picture into the
# next, built with cargo into ~/.local/bin from its tag on Codeberg; fedora-hyprland.txt
# brings what it builds against. Built again only when AWWW_TAG changes, which cargo's list
# of what it installed records.
install_awww() {
  if cargo install --list --root "$HOME/.local" 2>/dev/null | grep -qF "?tag=$AWWW_TAG#"; then
    log_info "awww already installed"
    return
  fi
  run_step "Building awww" cargo install --locked --force --root "$HOME/.local" \
    --git https://codeberg.org/LGFae/awww --tag "$AWWW_TAG" awww awww-daemon
}

# BlueZ's experimental D-Bus interfaces, for LibrePods, which watches through one of them
# (AdvertisementMonitor) for AirPods nearby that aren't connected yet: the case opening and
# their battery. Only the D-Bus ones (not KernelExperimental); nothing else uses them unless
# asked. Bluetooth restarts only when the setting changes, briefly dropping its devices.
bluez_experimental() {
  local conf=/etc/bluetooth/main.conf
  if grep -qx 'Experimental = true' "$conf" 2>/dev/null; then
    log_info "BlueZ's experimental interfaces already on"
    return
  fi
  log_step "Turning on BlueZ's experimental interfaces, for LibrePods"
  if grep -qE '^#?Experimental *=' "$conf"; then
    sudo sed -i -E 's/^#?Experimental *=.*/Experimental = true/' "$conf"
  else
    sudo sed -i '/^\[General\]/a Experimental = true' "$conf"
  fi
  sudo systemctl try-restart bluetooth
}
