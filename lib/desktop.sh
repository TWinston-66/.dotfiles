#!/usr/bin/env bash

set -euo pipefail

# Fedora's desktop, KDE Plasma or Hyprland, and the switch between them. Fedora KDE is what
# a machine starts as; choosing Hyprland installs it and removes Plasma at the next boot,
# and choosing KDE again puts Plasma back and removes Hyprland.

HYPRLAND_COPR=nett00n/hyprland
DNF_OFFLINE_STATE=/usr/lib/sysimage/libdnf5/offline/offline-transaction-state.toml

has_tty() { { : </dev/tty; } 2>/dev/null; }

# The desktop this machine has now: Hyprland once Plasma has gone, or once its removal is
# stored for the next boot with greetd as the login screen; KDE otherwise.
current_desktop() {
  if rpm -q hyprland >/dev/null 2>&1 && ! rpm -q plasma-workspace >/dev/null 2>&1; then
    echo hyprland
  elif rpm -q hyprland >/dev/null 2>&1 && [ -e "$DNF_OFFLINE_STATE" ] &&
    systemctl is-enabled --quiet greetd 2>/dev/null; then
    echo hyprland
  else
    echo kde
  fi
}

# Sets DOTFILES_DESKTOP to kde or hyprland: from the variable if it's set already, otherwise
# asked on the terminal (on /dev/tty, since bootstrap.sh's stdin is curl's pipe), with the
# current desktop first. Without a terminal, the current desktop stays.
choose_desktop() {
  local current choice
  current="$(current_desktop)"

  if [ -n "${DOTFILES_DESKTOP:-}" ]; then
    case "$DOTFILES_DESKTOP" in
    kde | hyprland) ;;
    *)
      echo "DOTFILES_DESKTOP must be kde or hyprland, not $DOTFILES_DESKTOP" >&2
      exit 1
      ;;
    esac
  elif ! has_tty; then
    DOTFILES_DESKTOP="$current"
  elif has_gum; then
    local kde="KDE Plasma" hypr="Hyprland"
    if [ "$current" = hyprland ]; then
      choice="$(gum choose --header "Desktop (now $hypr)" "$hypr" "$kde" </dev/tty)"
    else
      choice="$(gum choose --header "Desktop (now $kde)" "$kde" "$hypr" </dev/tty)"
    fi
    discard_terminal_replies
    case "$choice" in "$hypr") DOTFILES_DESKTOP=hyprland ;; *) DOTFILES_DESKTOP=kde ;; esac
  else
    # gum comes with fedora.txt, so a fresh machine asks without it.
    echo "Desktop: 1) KDE Plasma  2) Hyprland  (now $current; Enter keeps it)"
    read -r -p "> " choice </dev/tty
    case "$choice" in
    1) DOTFILES_DESKTOP=kde ;;
    2) DOTFILES_DESKTOP=hyprland ;;
    *) DOTFILES_DESKTOP="$current" ;;
    esac
  fi
  export DOTFILES_DESKTOP
  log_info "Desktop: $DOTFILES_DESKTOP"
}

# Installs the chosen desktop, or for KDE also removes Hyprland, when they differ from
# what's here. Runs before fedora-remove.txt, so the KDE apps it names stay gone after
# Plasma is put back. Plasma's removal, for Hyprland, waits for desktop_finish.
# DESKTOP_REBOOT is set to "offline" when the switch finishes in dnf's offline reboot, or
# to "plain" when an ordinary reboot does.
desktop_switch() {
  case "$DOTFILES_DESKTOP" in
  hyprland)
    enable_copr "$HYPRLAND_COPR"
    dnf_install "$DOTFILES_DIR/packages/fedora-hyprland.txt"
    greetd_setup
    ;;
  kde)
    # KDE's removal, stored by an earlier run for a reboot that hasn't happened yet.
    if [ -e "$DNF_OFFLINE_STATE" ] && rpm -q plasma-workspace >/dev/null 2>&1; then
      log_step "Dropping the stored offline transaction, which would remove KDE"
      sudo dnf offline clean
    fi
    if rpm -q hyprland >/dev/null 2>&1; then
      kde_restore
      greeter_use plasmalogin
      hyprland_remove
      DESKTOP_REBOOT=plain
    fi
    ;;
  esac
}

# Whether Plasma's removal is stored and still good. dnf drops a stored transaction once
# any other changes the installed packages (it compares the package database's cookie,
# which only root can read back), so it's stale when the database changed after it.
kde_removal_stored() {
  [ -e "$DNF_OFFLINE_STATE" ] &&
    grep -q '^cmd_line = .*remove --offline .*plasma-workspace' "$DNF_OFFLINE_STATE" &&
    ! [ /usr/lib/sysimage/rpm/rpmdb.sqlite -nt "$DNF_OFFLINE_STATE" ]
}

# Stores Plasma's removal for the next boot, for Hyprland, after every other change to the
# installed packages, which would make dnf drop it. A removal stored by an earlier run is
# stored again if anything has changed since. After the reboot, removes what only Plasma
# needed.
desktop_finish() {
  [ "$DOTFILES_DESKTOP" = hyprland ] || return 0
  if ! rpm -q plasma-workspace >/dev/null 2>&1; then
    kde_leftovers_remove
    return
  fi

  if kde_removal_stored; then
    log_info "KDE's removal is stored and waits for the reboot"
    DESKTOP_REBOOT=offline
    return
  fi
  if [ -e "$DNF_OFFLINE_STATE" ]; then
    log_step "Dropping a stored offline transaction that's out of date"
    sudo dnf offline clean
  fi
  if kde_remove; then
    greeter_use greetd
    DESKTOP_REBOOT=offline
  else
    log_err "KDE's removal wasn't stored; Plasma stays, and the next run asks again"
  fi
}

# Once Plasma is gone, what only it needed goes too: the KDE apps and services left behind
# (Konsole, Discover, System Settings, Akonadi with its MariaDB, Samba and the rest), which
# dnf marks as no longer needed but leaves. What the setup keeps is marked first.
kde_leftovers_remove() {
  mark_kept || { log_err "Couldn't mark what to keep, so KDE's leftovers stay"; return 0; }
  log_step "Removing what only KDE Plasma needed"
  sudo dnf autoremove -y
}

# Runs dnf so it lists its transaction and asks first, on the terminal, or answers yes
# when there's no one at one.
dnf_ask() {
  if has_tty; then
    sudo dnf "$@" </dev/tty
  else
    sudo dnf -y "$@"
  fi
}

# Marks what the setup keeps (fedora.txt, fedora-kde-keep.txt, fedora-hyprland.txt) as
# installed on purpose, so neither removing KDE nor dnf autoremove takes it. Prints dnf's
# output only on failure.
mark_kept() {
  local pkg name keep=() list out
  for list in fedora.txt fedora-kde-keep.txt fedora-hyprland.txt; do
    while IFS= read -r pkg || [ -n "$pkg" ]; do
      pkg="${pkg%%#*}"
      pkg="${pkg//[[:space:]]/}"
      [ -n "$pkg" ] || continue
      # By what packages provide, as dnf_install installs them (nodejs is nodejs22).
      if name="$(rpm -q --whatprovides --qf '%{NAME}\n' "$pkg" 2>/dev/null)"; then
        keep+=("${name%%$'\n'*}")
      fi
    done <"$DOTFILES_DIR/packages/$list"
  done
  log_step "Marking what the setup keeps as installed on purpose"
  if ! out="$(sudo dnf mark user -y "${keep[@]}" 2>&1)"; then
    echo "$out" >&2
    return 1
  fi
}

# Plasma goes in dnf's offline transaction, at the next boot, since removing its login
# manager stops it, and with it the session this runs in.
# Fedora KDE's identity package protects plasma-desktop from removal, so first it's swapped
# for the basic identity, found by the protecting package's name (Fedora's is
# fedora-release-identity-kde-desktop; Asahi has its own). Then everything the setup keeps
# is marked as installed on purpose, so dnf leaves it, and the KDE groups and Plasma's core
# are stored to go, with whatever only they needed. Fails, having stored nothing, when dnf
# was told no.
kde_remove() {
  local owner basic

  owner="$(rpm -qf --qf '%{NAME}\n' /etc/dnf/protected.d/plasma-desktop.conf 2>/dev/null || true)"
  if [ -n "$owner" ]; then
    basic="${owner%identity-*}identity-basic"
    log_step "Swapping $owner for $basic, which leaves Plasma removable"
    sudo dnf swap -y "$owner" "$basic" || return 1
  fi

  mark_kept || return 1

  log_step "Storing KDE Plasma's removal for the next boot"
  dnf_ask remove --offline @kde-desktop @kde-apps @kde-media @kde-pim \
    plasma-workspace plasma-desktop kwin plasma-login-manager kscreenlocker kf6-baloo-file
}

# Plasma back, through the KDE groups (not KDE PIM, which fedora-remove.txt removes anyway),
# with the KDE identity package back in place of the basic one.
kde_restore() {
  local basic prefix identity=""

  basic="$(rpm -qa --qf '%{NAME}\n' '*-release-identity-basic' | head -n 1)"
  if [ -n "$basic" ]; then
    prefix="${basic%basic}"
    for identity in "${prefix}kde-desktop" "${prefix}kde"; do
      dnf repoquery -q --qf '%{name}\n' "$identity" 2>/dev/null | grep -qx "$identity" && break
      identity=""
    done
  fi
  if [ -n "$identity" ]; then
    log_step "Swapping $basic back for $identity"
    sudo dnf swap -y "$basic" "$identity"
  fi

  log_step "Installing KDE Plasma"
  sudo dnf group install -y kde-desktop kde-apps kde-media
}

# Hyprland's packages, but not those something else installed requires (KDE's portal needs
# xdg-desktop-portal-gtk), not counting packages built with them (playerctl-libs needs
# playerctl): dnf would remove what requires them too. Those are only marked as installed
# for a dependency, so dnf takes them once nothing needs them. greetd and tuigreet stay
# installed, only disabled: removing greetd stops it, which would end a session it started.
hyprland_remove() {
  local pkg srpm requirer needed pkgs=() remove=() shared=()

  while IFS= read -r pkg || [ -n "$pkg" ]; do
    pkg="${pkg%%#*}"
    pkg="${pkg//[[:space:]]/}"
    [ -n "$pkg" ] || continue
    rpm -q "$pkg" >/dev/null 2>&1 && pkgs+=("$pkg")
  done <"$DOTFILES_DIR/packages/fedora-hyprland.txt"
  [ "${#pkgs[@]}" -gt 0 ] || return 0

  for pkg in "${pkgs[@]}"; do
    srpm="$(rpm -q --qf '%{SOURCERPM}' "$pkg")"
    needed=0
    while IFS=' ' read -r requirer _ && [ -n "$requirer" ]; do
      if [[ " ${pkgs[*]} " != *" $requirer "* ]] &&
        [ "$(rpm -q --qf '%{SOURCERPM}' "$requirer")" != "$srpm" ]; then
        needed=1
        break
      fi
    done < <(dnf repoquery -q --installed --whatrequires "$pkg" --qf '%{name}\n' 2>/dev/null | sort -u)
    if [ "$needed" -eq 1 ]; then shared+=("$pkg"); else remove+=("$pkg"); fi
  done

  if [ "${#shared[@]}" -gt 0 ]; then
    log_info "Keeping ${shared[*]}, which KDE needs too"
    sudo dnf mark dependency -y "${shared[@]}" >/dev/null 2>&1 || true
  fi
  if [ "${#remove[@]}" -gt 0 ]; then
    log_step "Removing ${remove[*]}"
    sudo dnf remove -y "${remove[@]}"
  fi
}

# The login screen the next boot shows: greetd or plasmalogin. Each is enabled as
# display-manager.service, so the other is disabled first. Neither is stopped or started,
# since that would end the running session.
greeter_use() {
  local greeter="$1" other
  case "$greeter" in greetd) other=plasmalogin ;; *) other=greetd ;; esac
  if systemctl is-enabled --quiet "$greeter" 2>/dev/null; then
    return
  fi
  log_step "Making $greeter the login screen from the next boot"
  sudo systemctl disable "$other" 2>/dev/null || true
  sudo systemctl enable "$greeter"
}

# greetd runs tuigreet, which lists the installed sessions, remembers the last user and
# their session, and shows the time. Fedora's tuigreet remembers them in greetd's own
# /var/lib/greetd, which its package sets up, labels and owns. The config is written only
# when it differs.
greetd_setup() {
  local config
  if ! rpm -q greetd tuigreet >/dev/null 2>&1; then
    log_step "Installing greetd and tuigreet"
    sudo dnf install -y greetd tuigreet
  fi

  config="$(cat <<'EOT'
[terminal]
vt = 1

[default_session]
command = "tuigreet --time --asterisks --remember --remember-user-session --sessions /usr/share/wayland-sessions"
user = "greetd"
EOT
)"

  if [ "$(cat /etc/greetd/config.toml 2>/dev/null)" != "$config" ]; then
    log_step "Setting greetd to run tuigreet"
    sudo tee /etc/greetd/config.toml >/dev/null <<<"$config"
  fi

  # An earlier version set up /var/cache/tuigreet for this, which tuigreet never used.
  if [ -e /etc/tmpfiles.d/tuigreet.conf ]; then
    log_step "Removing the unused /var/cache/tuigreet"
    sudo rm -f /etc/tmpfiles.d/tuigreet.conf
    sudo rm -rf /var/cache/tuigreet
    if command -v semanage >/dev/null 2>&1; then
      sudo semanage fcontext -d '/var/cache/tuigreet(/.*)?' 2>/dev/null || true
    fi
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
