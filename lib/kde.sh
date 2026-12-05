#!/usr/bin/env bash

set -euo pipefail

# KDE apps rewrite their config files whole when saving, which would replace a stowed link,
# so their settings are written in place with kwriteconfig6, as defaults.sh does on macOS.

# Whether KWin or plasmashell started before the last install of KWin, Plasma, KDE
# Frameworks or Qt, so is still running files that upgrade replaced. Changing such a
# session through D-Bus has crashed KWin, so its settings wait for a reboot. (KWin's
# memory map, which would show the replaced files, isn't readable without root.)
kde_session_outdated() {
  local pid started installed
  installed="$(rpm -qa --qf '%{INSTALLTIME}\n' 'kwin*' 'plasma-workspace*' 'libplasma*' 'kf6-*' 'qt6-*' |
    sort -n | tail -n 1)"
  [ -n "$installed" ] || return 1
  for pid in $(pgrep -u "$UID" -x 'kwin_wayland|plasmashell'); do
    started=$(($(date +%s) - $(ps -o etimes= -p "$pid")))
    [ "$started" -lt "$installed" ] && return 0
  done
  return 1
}

kde_setup() {
  log_step "Applying KDE settings"

  if kde_session_outdated; then
    log_err "KDE was upgraded under the running session; its settings wait for a reboot"
    KDE_SETUP_PENDING=1
    return
  fi

  ### THEME ###
  # Gruvbox Material, from the scheme the fedora package stows into color-schemes, with
  # its blue as the accent (in place of any custom or wallpaper accent). GTK apps follow it
  # through Breeze-GTK. Applying a scheme copies its colours into kdeglobals, so it's a
  # command rather than a stowed kdeglobals.
  local line
  plasma-apply-colorscheme GruvboxMaterial 2>&1 | while IFS= read -r line; do
    if [ -n "$line" ]; then log_info "$line"; fi
  done
  plasma-apply-colorscheme --accent-color '#7daea3' 2>&1 | while IFS= read -r line; do
    if [ -n "$line" ]; then log_info "$line"; fi
  done
  # The Gruvbox Plus icons upstream.sh installs, through the helper System Settings uses,
  # which also tells running apps. Without it, they take the icons at the next login.
  if [ -x /usr/libexec/plasma-changeicons ]; then
    /usr/libexec/plasma-changeicons Gruvbox-Plus-Dark 2>&1 | while IFS= read -r line; do
      if [ -n "$line" ]; then log_info "$line"; fi
    done
  else
    kwriteconfig6 --file kdeglobals --group Icons --key Theme Gruvbox-Plus-Dark
    log_info "Gruvbox Plus icons set; they take effect at the next login"
  fi

  ### KEYBOARD ###
  # Held keys repeat (rather than offer accents), after 225 ms, 33 times a second: macOS's
  # InitialKeyRepeat 15 and KeyRepeat 2. Takes effect at the next login.
  kwriteconfig6 --file kcminputrc --group Keyboard --key KeyRepeat repeat
  kwriteconfig6 --file kcminputrc --group Keyboard --key RepeatDelay 225
  kwriteconfig6 --file kcminputrc --group Keyboard --key RepeatRate 33

  ### TRACKPAD ###
  # Natural scrolling, as on the Mac. KWin keeps it per device, in kcminputrc groups named
  # by vendor and product IDs, so it's set on each touchpad through KWin's D-Bus API, and
  # KWin saves it there. A touchpad first connected later starts with KDE's default.
  local devices device touchpads=0
  if devices="$(busctl --user -j get-property org.kde.KWin /org/kde/KWin/InputDevice \
    org.kde.KWin.InputDeviceManager devicesSysNames 2>/dev/null)"; then
    for device in $(jq -r '.data[]' <<<"$devices"); do
      if [ "$(busctl --user -j get-property org.kde.KWin "/org/kde/KWin/InputDevice/$device" \
        org.kde.KWin.InputDevice touchpad | jq -r .data)" = true ]; then
        busctl --user set-property org.kde.KWin "/org/kde/KWin/InputDevice/$device" \
          org.kde.KWin.InputDevice naturalScroll b true
        log_info "Natural scrolling on for $(busctl --user -j get-property org.kde.KWin \
          "/org/kde/KWin/InputDevice/$device" org.kde.KWin.InputDevice name | jq -r .data)"
        touchpads=$((touchpads + 1))
      fi
    done
    if [ "$touchpads" -eq 0 ]; then log_info "No touchpad found"; fi
  else
    log_info "KWin isn't running; scrolling stays as it is"
  fi

  ### DISPLAYS ###
  # The 32" 4K external at 3840x2160 60 Hz, scaled 1.25 (looks like 3072x1728), as the
  # main display. It's found as the connected screen that isn't the built-in panel (type 7)
  # and has a 4K mode, as displays.sh finds it by type on macOS. KScreen saves it per
  # monitor. A monitor whose DisplayPort Ver. is set to 1.1 in its menu advertises only
  # HBR1 lanes, too slow for 4K at 60 Hz, so it offers 4K at 30 Hz alone.
  local outputs external
  if outputs="$(kscreen-doctor -j 2>/dev/null)"; then
    external="$(jq -r 'first(.outputs[] | select(.connected and .type != 7
      and any(.modes[]; .size.width == 3840 and .size.height == 2160)) | .name) // empty' <<<"$outputs")"
    if [ -z "$external" ]; then
      log_info "No 4K external screen connected; displays stay as they are"
    elif jq -e --arg name "$external" '.outputs[] | select(.name == $name)
      | any(.modes[]; .name == "3840x2160@60")' <<<"$outputs" >/dev/null; then
      kscreen-doctor "output.$external.enable" "output.$external.mode.3840x2160@60" \
        "output.$external.scale.1.25" "output.$external.priority.1" >/dev/null
      log_info "$external at 3840x2160 60 Hz, scaled 1.25, as the main display"
    else
      log_info "$external offers 4K only at 30 Hz; set the monitor's DisplayPort Ver. to 1.2"
    fi
  else
    log_info "KScreen isn't running; displays stay as they are"
  fi

  ### HOT CORNERS ###
  # The top-left corner opens the Overview by default; 9 is no screen edge.
  kwriteconfig6 --file kwinrc --group Effect-overview --key BorderActivate 9
  dbus-send --session --type=method_call --dest=org.kde.KWin /KWin org.kde.KWin.reconfigure || true

  ### SHORTCUTS ###
  # Meta+Up maximizes (a toggle, so it also restores), keeping Meta+PgUp, instead of
  # quick-tiling to the top. Through kglobalaccel's D-Bus API, since it keeps shortcuts in
  # memory and rewrites kglobalshortcutsrc over any edit; it saves them there itself. Keys
  # are Qt key codes: Meta is 0x10000000, Up 0x01000013 and PgUp 0x01000016.
  # Quick Tile Top gives up Meta+Up first, or Maximize couldn't take it.
  local kglobalaccel=(busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel)
  if "${kglobalaccel[@]}" setForeignShortcutKeys 'asa(ai)' \
    4 kwin "Window Quick Tile Top" KWin "Quick Tile Window to the Top" 0 2>/dev/null; then
    # KWin, which hosts kglobalaccel, has crashed on this call when running files an
    # upgrade replaced; kde_session_outdated keeps that from happening, and any other
    # failure is reported rather than stopping the setup.
    if "${kglobalaccel[@]}" setForeignShortcutKeys 'asa(ai)' \
      4 kwin "Window Maximize" KWin "Maximize Window" 2 1 285212691 1 285212694 2>/dev/null; then
      log_info "Meta+Up maximizes"
    else
      log_err "Couldn't give Maximize Meta+Up; set it in System Settings > Shortcuts > KWin"
    fi
  else
    log_info "kglobalaccel isn't running; the shortcuts stay as they are"
  fi

  ### CLOCK ###
  # The panel clock in 24-hour time (2; 1 follows the locale), leaving US dates everywhere.
  # Through Plasma's scripting, since plasmashell rewrites its panel config while running.
  # It reports each clock it set, or that there was none.
  # An en_DK time format, from before, would keep dates ISO, so it goes.
  kwriteconfig6 --file plasma-localerc --group Formats --key LC_TIME --delete
  local clock_result
  if clock_result="$(dbus-send --session --print-reply --type=method_call --dest=org.kde.plasmashell \
    /PlasmaShell org.kde.PlasmaShell.evaluateScript string:'
      var found = 0;
      panels().forEach(function (panel) {
        panel.widgets("org.kde.plasma.digitalclock").forEach(function (clock) {
          clock.currentConfigGroup = ["Appearance"];
          clock.writeConfig("use24hFormat", 2);
          clock.reloadConfig();
          found++;
          print("Panel clock " + clock.id + " set to 24-hour (now " + clock.readConfig("use24hFormat", "unset") + ")");
        });
      });
      if (!found) print("No digital clock found on a panel");')"; then
    # The reply is a header line, then the printed lines as one string: string "...".
    tail -n +2 <<<"$clock_result" | sed -e '1s/^ *string "//' -e '$s/"$//' | while IFS= read -r line; do
      if [ -n "$line" ]; then log_info "$line"; fi
    done
  else
    log_info "Plasma isn't running; the clock stays as it is"
  fi

  ### PANEL ###
  # The application launcher shows the Fedora logo, and the task manager pins the file
  # manager, the browser, Evolution, Ghostty, Zed, Cryptomator and System Settings, in
  # that order.
  # Solaar's icon is always shown in the system tray rather than in its popup, added to
  # whatever else is shown there (Solaar's tray icon is named indicator-solaar).
  # Through Plasma's scripting, as the clock is, reporting each one it set.
  local panel_result
  if panel_result="$(dbus-send --session --print-reply --type=method_call --dest=org.kde.plasmashell \
    /PlasmaShell org.kde.PlasmaShell.evaluateScript string:'
      var launchers = 0, taskManagers = 0;
      panels().forEach(function (panel) {
        panel.widgets().forEach(function (widget) {
          if (["org.kde.plasma.kickoff", "org.kde.plasma.kicker", "org.kde.plasma.kickerdash"].indexOf(widget.type) >= 0) {
            widget.currentConfigGroup = ["General"];
            widget.writeConfig("icon", "start-here-fedora");
            widget.reloadConfig();
            launchers++;
            print("Launcher " + widget.id + " shows the Fedora logo\n");
          } else if (["org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"].indexOf(widget.type) >= 0) {
            widget.currentConfigGroup = ["General"];
            widget.writeConfig("launchers", [
              "preferred://filemanager",
              "preferred://browser",
              "applications:org.gnome.Evolution.desktop",
              "applications:com.mitchellh.ghostty.desktop",
              "applications:dev.zed.Zed.desktop",
              "applications:org.cryptomator.Cryptomator.desktop",
              "applications:systemsettings.desktop"
            ]);
            widget.reloadConfig();
            taskManagers++;
            print("Task manager " + widget.id + " pins its seven apps\n");
          } else if (widget.type === "org.kde.plasma.systemtray") {
            widget.currentConfigGroup = ["General"];
            var shown = widget.readConfig("shownItems", []);
            if (typeof shown === "string") shown = shown ? shown.split(",") : [];
            if (shown.indexOf("indicator-solaar") < 0) shown.push("indicator-solaar");
            widget.writeConfig("shownItems", shown);
            widget.reloadConfig();
            print("System tray " + widget.id + " always shows Solaar\n");
          }
        });
      });
      if (!launchers) print("No application launcher found on a panel\n");
      if (!taskManagers) print("No task manager found on a panel");')"; then
    tail -n +2 <<<"$panel_result" | sed -e '1s/^ *string "//' -e '$s/"$//' | while IFS= read -r line; do
      if [ -n "$line" ]; then log_info "$line"; fi
    done
  else
    log_info "Plasma isn't running; the panel stays as it is"
  fi

  ### BATTERY ###
  # The battery shows its percentage in the panel. It lives in the system tray, which keeps
  # its applets in its own config group, out of reach of Plasma's scripting, so the setting
  # is written into the panel config directly. plasmashell rewrites that file while running,
  # so it's stopped around the write, and only when the setting is missing.
  local appletsrc="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" header group stopped=0
  local -a headers=() args=()
  mapfile -t headers < <(awk '/^\[/ { h = $0 } $0 == "plugin=org.kde.plasma.battery" { print h }' \
    "$appletsrc" 2>/dev/null)
  for header in "${headers[@]}"; do
    # [Containments][2][Applets][7][Applets][15] is one --group per name.
    header="${header#[}"
    header="${header%]}"
    args=()
    while IFS= read -r group; do args+=(--group "$group"); done <<<"${header//\]\[/$'\n'}"
    args+=(--group Configuration --group General --key showPercentage)
    if [ "$(kreadconfig6 --file "$appletsrc" "${args[@]}")" = true ]; then
      log_info "Battery already shows its percentage"
      continue
    fi
    if [ "$stopped" -eq 0 ] && systemctl --user is-active --quiet plasma-plasmashell.service; then
      systemctl --user stop plasma-plasmashell.service
      stopped=1
    fi
    kwriteconfig6 --file "$appletsrc" "${args[@]}" true
    log_info "Battery shows its percentage"
  done
  if [ "$stopped" -eq 1 ]; then systemctl --user start plasma-plasmashell.service; fi
  if [ "${#headers[@]}" -eq 0 ]; then log_info "No battery found in a system tray"; fi

  ### SCREENSHOTS ###
  # Spectacle saves PNGs to ~/Documents/Screenshots, named like macOS's "shot <date> at <time>".
  mkdir -p "$HOME/Documents/Screenshots"
  kwriteconfig6 --file spectaclerc --group ImageSave --key imageSaveLocation "file://$HOME/Documents/Screenshots/"
  kwriteconfig6 --file spectaclerc --group ImageSave --key preferredImageFormat PNG
  kwriteconfig6 --file spectaclerc --group ImageSave --key imageFilenameTemplate "shot <yyyy>-<MM>-<dd> at <HH>.<mm>.<ss>"

  kde_apps_setup
}

# Settings for the KDE apps kept on Hyprland too, through kwriteconfig6, as for Plasma.
kde_apps_setup() {
  ### DOLPHIN ###
  # One view for every folder (Dolphin's default), and that view: Details, hidden files
  # shown, folders first. Version 4 is the format Dolphin writes, so it doesn't redo it.
  local view="$HOME/.local/share/dolphin/view_properties/global/.directory"
  mkdir -p "${view%/*}"
  kwriteconfig6 --file dolphinrc --group General --key GlobalViewProps true
  kwriteconfig6 --file "$view" --group Dolphin --key Version 4
  kwriteconfig6 --file "$view" --group Dolphin --key ViewMode 1
  kwriteconfig6 --file "$view" --group Dolphin --key SortFoldersFirst true
  kwriteconfig6 --file "$view" --group Settings --key HiddenFilesShown true
  kwriteconfig6 --file dolphinrc --group General --key ShowFullPathInTitlebar true
  # Gruvbox Material in Dolphin's own colour setting, which outside Plasma it otherwise takes
  # from qt6ct only in part, leaving it light.
  kwriteconfig6 --file dolphinrc --group UiSettings --key ColorScheme GruvboxMaterial

  ### DEFAULT TERMINAL ###
  # Ghostty for "Open Terminal Here" and anything else KDE opens a terminal for.
  kwriteconfig6 --file kdeglobals --group General --key TerminalApplication ghostty
  kwriteconfig6 --file kdeglobals --group General --key TerminalService com.mitchellh.ghostty.desktop

  ### OKULAR ###
  # Shift-click in a PDF built with synctex jumps to that line in Zed (inverse search;
  # forward search is tex-forward-search). Zed by full path, since Okular started from the
  # menu doesn't have ~/.local/bin on PATH.
  kwriteconfig6 --file okularpartrc --group "Core General" --key ExternalEditor Custom
  kwriteconfig6 --file okularpartrc --group "Core General" --key ExternalEditorCommand "$HOME/.local/bin/zed %f:%l"
}
