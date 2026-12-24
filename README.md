<p align="center">
  <img src=".github/assets/banner.svg" alt="dotfiles" width="100%">
</p>

<p align="center">
  <a href="https://www.apple.com/macos"><img src="https://img.shields.io/badge/macOS_(Apple_Silicon)-Homebrew-D8A657?style=flat-square&labelColor=32302F&logo=apple&logoColor=D4BE98" alt="macOS with Homebrew"></a>
  <a href="https://fedoraproject.org/kde/"><img src="https://img.shields.io/badge/Fedora_KDE_and_Hyprland-dnf_%2B_Flathub-7DAEA3?style=flat-square&labelColor=32302F&logo=fedora&logoColor=D4BE98" alt="Fedora with KDE Plasma and Hyprland, dnf and Flathub"></a>
  <a href="https://www.gnu.org/software/stow/"><img src="https://img.shields.io/badge/linked%20with-GNU%20Stow-89B482?style=flat-square&labelColor=32302F" alt="GNU Stow"></a>
  <a href="https://github.com/TWinston-66/.dotfiles/releases"><img src="https://img.shields.io/github/v/release/TWinston-66/.dotfiles?style=flat-square&color=A9B665&labelColor=32302F" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-D3869B?style=flat-square&labelColor=32302F" alt="MIT license"></a>
</p>

<p align="center">
  <b>A Mac or a Fedora laptop, set up in one command.</b><br>
  Ghostty, tmux, zsh and Zed in Gruvbox Material, plus the packages and system settings around them.
</p>

## Why these dotfiles

- **One command per machine.** `bootstrap.sh` clones the repo and runs `dotfiles.sh`,
  which works out whether it's on macOS or Fedora and does the rest. It's safe to re-run:
  anything already installed or set is skipped.
- **Nothing gets lost.** Any file Stow would replace is moved to `~/.dotfiles-backup/`
  first, in a folder stamped with the date.
- **Edits apply live.** Configs are symlinked rather than copied, so a change takes
  effect without re-running anything.

Everything that takes colours wears Gruvbox Material with a blue accent: Ghostty, tmux,
the prompt, fzf, syntax highlighting, delta, bat, lazygit, btop, Zed, the macOS accent,
KDE Plasma, GTK apps, and on Hyprland its borders, Waybar, notifications, fuzzel, hyprlock,
Qt apps and the wallpapers, recoloured to the palette.
fastfetch names its colours rather than giving hex, so it takes Ghostty's palette too.

Runs on Apple Silicon Macs and on Fedora (x86 or Asahi) with KDE Plasma and Hyprland side by side.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/TWinston-66/.dotfiles/main/bootstrap.sh | bash
```

This clones the repo to `~/.dotfiles` (override with `DOTFILES_DIR`) and runs
`dotfiles.sh`. On Fedora, install git first if it's missing: `sudo dnf install git-core`.

## What it does

**On macOS**

1. Installs the Xcode Command Line Tools, Homebrew, `packages/Brewfile` and `packages/common.txt`, plus Claude Code and pi,
   and upgrades what Homebrew already has.
2. Copies the SSH key from the drive labelled `DB`, if it's plugged in, trusts GitHub's
   published host keys, asks once for the key's passphrase (the keychain keeps it), and links
   the configs with Stow.
3. Installs tmux's plugins.
4. Sets zsh as the login shell.
5. Applies system defaults, the display layout and Touch ID for `sudo`.

**On Fedora**

Fedora KDE is the starting point, and Hyprland is installed beside Plasma.

0. Installs Hyprland from COPR `nett00n/hyprland` with `packages/fedora-hyprland.txt`
   (Waybar, SwayNotificationCenter, fuzzel, hyprlock, hypridle and the rest), and greetd with
   tuigreet as the login screen from the next boot, in Gruvbox Material
   (`greetd/tuigreet-gruvbox`), greeting you and showing the date and time as the lock screen
   does. It lists both sessions (F3 picks one) and remembers the last. On Asahi the console
   it's drawn in gets Terminus at 28 pixels, about as large on the MacBook's panel as the
   kernel's font on the x86 laptop's. A machine an earlier version left with Hyprland alone
   gets Plasma back.
1. Upgrades the system with dnf and Flatpak, installs `packages/common.txt` and `packages/fedora.txt` with dnf
   (Ghostty and gping from COPR) and `packages/flathub.txt` from Flathub, removes the Fedora KDE apps in
   `packages/fedora-remove.txt` (KDE PIM, games, chat, remote desktop and a few
   utilities), and enables Tailscale with its tray icon (accepting advertised routes).
   OneDrive comes from Fedora's `onedrive` (abraunegg's client) and syncs `~/OneDrive` on
   both desktops once you've signed in (`onedrive`, then a re-run starts its user unit).
2. Installs what Fedora doesn't package from upstream: starship, lazygit, lazydocker,
   sesh, gitmux, Zed, the ArtCraft Launcher, the Symbols Nerd Font, the Gruvbox Plus icons,
   Claude Code, pi, Criterion, credentialsd for passkeys in Firefox, LibrePods for AirPods (with BlueZ's
   experimental interfaces on, so it notices them nearby), gowall, and for Hyprland, awww.
   The Capitaine cursors in Gruvbox are the cursor on both desktops.
3. Installs the udev rule that lets Chromium reach the keyboard for VIA.
4. Copies the SSH key from the drive labelled `DB`, if it's plugged in, trusts GitHub's
   published host keys, links the configs with Stow, installs tmux's plugins and sets zsh as the login shell. Apps you never open
   from a launcher (TeX Live's viewers, crash reporters, LibreOffice Math and Draw and a
   few more) are hidden from it, though they still open their files.
5. Sets the Gruvbox theme for GTK apps on both desktops (adw-gtk3, coloured by a stowed
   `gtk.css` that libadwaita apps and Flatpaks read too, which Plasma's own GTK module is
   kept from replacing with Breeze), and Dolphin, Ghostty as the terminal and Okular's jump
   back to Zed for the KDE apps.
   From a Plasma session, applies its settings (from Hyprland, they wait for a run from
   Plasma): the Gruvbox Material colours, icons and cursor, the 4K external at 60 Hz
   and 1.25 scale, key repeat, natural scrolling, no hot corner, Meta+Up to maximize,
   Dolphin, Spectacle, a 24-hour clock, the panel's Fedora launcher icon, pinned apps,
   Solaar and the battery percentage.
   For Hyprland, sets the Gruvbox theme for Qt apps (through qt6ct), full-colour Gruvbox Plus
   icons for fuzzel, and checks `hyprland.lua` with Hyprland itself.
   Its keybindings are Hyprland's defaults, except Alt+Space for the menu (Apps first, which opens the launcher, then Capture,
   Notifications, Style, Settings, Update and Power, each its own list, and anything in any
   of them, or any app, found by typing at the top, app names first; Escape goes back), Super+T for
   the terminal, Super+B for Firefox and Super+F for the file manager, plus Print for a
   screenshot of a region, marked up in Satty, Shift+Print to record the screen without sound
   to `~/Videos/Recordings` (again, or the red dot in Waybar, to stop), Super+L to lock, Super+Ctrl+arrows to
   resize and Super+Ctrl+R to even it out again, Super+Enter for fullscreen,
   Super+Shift+arrows to swap windows, Super+V for the clipboard history (cliphist, in
   fuzzel; Shift+Delete forgets an entry) with Super+Shift+V to float a window, Super+M for the power menu (lock,
   sleep, log out, restart, shut down), and Alt+Tab back to the window used last (Tab again
   with Alt held to go further back, Shift+Tab forward). Beside the workspaces, Waybar has buttons for do
   not disturb, the night light (hyprsunset), the notification list, which slides in from
   the right as on macOS (also Super+N), and a coffee cup (or Settings › Stay awake in the menu) that keeps the screens from
   locking or turning off, then a count of dnf and Flatpak updates while there are any (click
   to upgrade with `dotfiles.sh` in a terminal) and a mark that's there only while Caps Lock is on.
   When a network wants you to sign in to a captive portal first, a notification and a yellow
   button in Waybar open its sign-in page. Hovering the power profile shows the battery's
   health: how much it holds against new, its cycles, charging mode, temperature and age. A red light shows while an app uses the mic or captures the
   screen, and the sound island adds a red crossed-out mic while the mic is muted
   (middle-click toggles it). While anything plays, an island before the tray shows what
   (click to pause, scroll to skip, right-click for another player). Each workspace button shows an icon for each window on it. The
   sound mixer, Bluetooth, network settings, Solaar and file pickers float, and Firefox's
   picture-in-picture is pinned to a corner. Windows without the focus are dimmed a little.
   The cursor is Capitaine Cursors in Gruvbox. The lock screen greets you above the time and
   date and shows the battery and what's playing, and the screen dims 30 seconds before it locks. Right-clicking the volume picks the sound output, and
   right-clicking the battery opens the power menu. Critical notifications warn at 20%, 10% and
   5% battery, before UPower turns the laptop off at 2%. Critical notifications play a sound,
   as do plugging in and unplugging (from Plasma's Ocean theme); others stay silent.
   With another screen plugged in, workspaces 1-5 stay on the laptop's panel and 6-10 on the
   other screen (Super+0 is 10), all of them there even when empty. Closing the lid with
   another screen plugged in turns the laptop's panel off, and opening it brings the panel back.

## Configs

bat, btop, fastfetch, ghostty, git, gitmux, lazygit, pi, sesh, ssh, starship, tealdeer, tmux, zed
and zsh, each a Stow package laid out like `$HOME`. The `macos` and `fedora` packages
hold the few files that differ by OS (Ghostty's keys, the LaTeX viewer, KDE's colour
scheme), and only the current OS's is linked. The `asahi` package, linked on Fedora Asahi
alone, holds Ghostty's smaller font size and Hyprland's scale for the MacBook's panel. On Fedora, GTK's colours
are in the `fedora` package, and the `kde` and `hyprland` packages are linked too (Plasma's
login script that clears the variables Hyprland leaves in systemd's environment, Hyprland's
config, Waybar, swaync, fuzzel, hyprlock, hypridle, gowall's Gruvbox theme, and the menu, the screenshot, power menu,
sound output, night light, wallpaper, updates and captive-portal scripts). Pictures in `~/Pictures/Wallpapers` (the ones in
`hyprland/Pictures/Wallpapers` are linked there, so every machine has them) take
turns as the wallpaper and lock screen, a new one each login, drawn by awww, which grows
the next one out from the cursor when Waybar's wallpaper button is clicked. gowall
recolours each to Gruvbox Material (kept in `~/.cache/wallpapers`); right-clicking the
button turns that off or on. KDE's settings are written with `kwriteconfig6` rather
than linked, since KDE rewrites its own files. macOS tiles windows itself, with mostly
Rectangle's shortcuts, which `lib/defaults.sh` sets.

## Update

```sh
~/.dotfiles/dotfiles.sh                # upgrade packages, re-link configs and re-run setup
```

Bumping `VERSION` on `main` publishes a GitHub release.

## Test

```sh
tests/all.sh             # all of them at once, each into its own log
tests/check-configs.sh   # every config and script read by its own program, as Fedora and as Asahi
tests/scripts.sh         # what the Waybar scripts (captive-portal, updates, stay-awake) do
tests/stow.sh            # both desktops' links, in a throwaway HOME
tests/desktops.sh        # the package lists, and both desktops installed, in a Fedora KDE container
```

`check-configs.sh` runs ShellCheck and has Hyprland, hypridle, fuzzel, Ghostty, tmux, git,
ssh, udev and desktop-file-validate read what they read, checks Waybar's modules and that
each script a config runs is there, and parses every JSON, YAML and TOML file. Where a
program only reports errors, it's shown a broken config first, so the check is known to
work. `scripts.sh` and `stow.sh` run in a throwaway HOME, the first with stand-ins for
nmcli, tailscale, firefox, dnf and the rest. `check-configs.sh` and `desktops.sh` run in
rootless podman containers, built on first use (`--rebuild` builds them again). None of
them change anything on the machine, and they can run at the same time.

## License

[MIT](LICENSE)
