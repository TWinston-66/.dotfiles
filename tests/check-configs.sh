#!/usr/bin/env bash

# Checks every config and script in the repo with the program that reads it, in a rootless
# podman container with Hyprland from the setup's COPR and Ghostty from its own. The
# packages are copied into a throwaway HOME laid out as Stow would link them, once as
# Fedora and once as Fedora Asahi (with the asahi package), so each program finds its
# config, and the files it includes, where it would on a real machine. Where a program
# only reports errors rather than failing, a config broken on purpose is checked first, so
# a check that finds nothing means the program did read the file. Pass --rebuild to build
# the image again.

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE=dotfiles-test-hyprland
FEDORA="${FEDORA_VERSION:-44}"
COPR="$(sed -n 's/^HYPRLAND_COPR=//p' "$DOTFILES_DIR/lib/desktop.sh")"

if [ "${1:-}" = --rebuild ] || ! podman image exists "$IMAGE"; then
  echo "Building $IMAGE (Fedora $FEDORA with Hyprland from $COPR)"
  log="$(mktemp)"
  if ! podman build -t "$IMAGE" - >"$log" 2>&1 <<CONTAINERFILE
FROM registry.fedoraproject.org/fedora:$FEDORA
RUN dnf install -y dnf5-plugins && dnf copr enable -y $COPR && dnf copr enable -y scottames/ghostty && \
    dnf install -y hyprland hypridle fuzzel ghostty tmux zsh git openssh-clients \
      systemd-udev desktop-file-utils ShellCheck lua jq python3-pyyaml ruby gcc && dnf clean all
# hypridle can abort when it finds no Wayland display, and the host's systemd-coredump records
# crashes from containers too, which Plasma then reports. Loaded into hypridle below,
# this has abort() exit with the same status instead, leaving no core dump behind.
RUN printf '#include <unistd.h>\\nvoid abort(void) { _exit(134); }\\n' >/tmp/noabort.c && \
    gcc -shared -fPIC -o /usr/local/lib64/noabort.so /tmp/noabort.c && rm /tmp/noabort.c
CONTAINERFILE
  then
    tail -n 30 "$log"
    exit 1
  fi
  rm -f "$log"
fi

# Unprivileged, since Hyprland refuses to run as root. The repo is mounted read-only with a
# shared SELinux label (z, not Z), so other tests' containers can mount it at the same time.
podman run --rm -i --user 1000:1000 --userns=keep-id -v "$DOTFILES_DIR":/dotfiles:ro,z \
  -e XDG_RUNTIME_DIR=/tmp "$IMAGE" bash -s <<'CHECKS'
cd /dotfiles
fails=0
result() { if [ "$1" -eq 0 ]; then echo "PASS  $2"; else echo "FAIL  $2"; fails=$((fails + 1)); fi; }

# A HOME with the packages copied in as Stow links them: the shared ones, then Fedora's and
# its desktops', and on Asahi the asahi package too.
eval "$(grep '^DOTFILES_STOW_PACKAGES=' lib/stow.sh)"
make_home() {
  local home pkg
  home="$(mktemp -d)"
  for pkg in "${DOTFILES_STOW_PACKAGES[@]}" fedora kde hyprland "$@"; do cp -a "$pkg/." "$home/"; done
  echo "$home"
}
fedora_home="$(make_home)"
asahi_home="$(make_home asahi)"

echo "-- scripts"
# SC2034: variables set in lib/ and read in dotfiles.sh, which ShellCheck sees one file at a time.
shellcheck -x -s bash -S warning -e SC2034 dotfiles.sh bootstrap.sh lib/*.sh tests/*.sh \
  hyprland/.local/bin/* tmux/.config/tmux/resurrect-drop.sh kde/.config/plasma-workspace/env/hyprland-env.sh
result $? "ShellCheck, bash scripts"
shellcheck -s sh -S warning greetd/* fedora/.local/bin/* macos/.local/bin/*
result $? "ShellCheck, sh scripts"
zsh -n zsh/.zshrc
result $? ".zshrc is valid zsh"
ruby -c packages/Brewfile >/dev/null
result $? "the Brewfile is valid Ruby"

# Each script a config runs from ~/.local/bin is in the repo, unless the setup installs it
# there (awww, starship, zed and others, named in lib/).
missing=""
for name in $(grep -rhoE '(\.local/bin/|\$bin/)[A-Za-z0-9_.-]+' hyprland kde fedora asahi greetd | sed 's#.*/##' | sort -u); do
  ls ./*/.local/bin/"$name" >/dev/null 2>&1 && continue
  grep -rqwF -- "$name" lib dotfiles.sh && continue
  missing="$missing $name"
done
[ -z "$missing" ] || echo "  not in the repo or installed by the setup:$missing"
result "$([ -z "$missing" ] && echo 0 || echo 1)" "every script the configs run is there"
notexec="$(git ls-files -s -- '*/.local/bin/*' greetd | awk '$1 != "100755" {print $4}')"
[ -z "$notexec" ] || echo "  not executable: $notexec"
result "$([ -z "$notexec" ] && echo 0 || echo 1)" "scripts are executable in git"

echo "-- Hyprland"
for f in hyprland/.config/hypr/hyprland.lua asahi/.config/hypr/machine.lua; do
  luac -p "$f"
  result $? "$(basename "$f") is valid Lua"
done
# Hyprland finds a broken config, then accepts the repo's, on each machine.
broken="$(mktemp -d)"
mkdir -p "$broken/.config/hypr"
echo 'hl.monitor({ output = ' >"$broken/.config/hypr/hyprland.lua"
! HOME="$broken" Hyprland --verify-config 2>&1 | grep -qx "config ok"
result $? "Hyprland rejects a broken config (the check works)"
for machine in fedora asahi; do
  home="${machine}_home"
  out="$(HOME="${!home}" Hyprland --verify-config 2>&1)"
  grep -qx "config ok" <<<"$out"
  result $? "Hyprland accepts hyprland.lua ($machine)"
  grep -qx "config ok" <<<"$out" || sed -n '/Config parsing result/,$p' <<<"$out"
done

# hypridle reads its config before connecting to Wayland, which isn't there, and reports
# errors in its syntax (not unknown settings) first. hyprlock can't be checked this way: it
# needs Wayland before it reads its config.
hypridle_out() { HOME="$1" LD_PRELOAD=/usr/local/lib64/noabort.so timeout 5 hypridle 2>&1; }
cp -a "$fedora_home/." "$broken/"
echo 'general {' >>"$broken/.config/hypr/hypridle.conf"
grep -q "Config has errors" <<<"$(hypridle_out "$broken")"
result $? "hypridle reports a broken hypridle.conf (the check works)"
out="$(hypridle_out "$fedora_home")"
grep -qF "Using config file: $fedora_home/.config/hypr/hypridle.conf" <<<"$out" && ! grep -q "Config has errors" <<<"$out"
result $? "hypridle accepts hypridle.conf"
grep -A3 "Config has errors" <<<"$out" || true

# clipboard.ini and menu.ini include fuzzel.ini from ~/.config/fuzzel.
for ini in fuzzel clipboard menu; do
  HOME="$fedora_home" fuzzel --check-config --config "$fedora_home/.config/fuzzel/$ini.ini"
  result $? "fuzzel accepts $ini.ini"
done

# Waybar's config is JSON with comments. Each custom module and group it shows is defined,
# and each script those run is in the repo.
waybar="$(sed 's#^[[:space:]]*//.*##' hyprland/.config/waybar/config.jsonc)"
jq -e . <<<"$waybar" >/dev/null
result $? "Waybar's config is valid JSON"
undefined="$(jq -r '. as $c | ([.["modules-left","modules-center","modules-right"][]] +
  [to_entries[] | select(.key | startswith("group/")) | .value.modules[]]) | unique[]
  | select(startswith("custom/") or startswith("group/")) | select($c[.] == null)' <<<"$waybar")"
[ -z "$undefined" ] || echo "  shown but not defined: $undefined"
result "$([ -z "$undefined" ] && echo 0 || echo 1)" "every Waybar module shown is defined"
unused="$(jq -r '. as $c | ([.["modules-left","modules-center","modules-right"][]] +
  [to_entries[] | select(.key | startswith("group/")) | .value.modules[]]) as $shown
  | keys[] | select(startswith("custom/") or startswith("group/")) | select(. as $k | $shown | index($k) | not)' <<<"$waybar")"
[ -z "$unused" ] || echo "  defined but not shown: $unused"
result "$([ -z "$unused" ] && echo 0 || echo 1)" "every Waybar module defined is shown"
jq -e . hyprland/.config/swaync/config.json >/dev/null
result $? "swaync's config is valid JSON"

echo "-- other programs"
for machine in fedora asahi; do
  home="${machine}_home"
  out="$(HOME="${!home}" XDG_CONFIG_HOME="${!home}/.config" ghostty +validate-config 2>&1)"
  result $? "Ghostty accepts its config ($machine)"
  [ -z "$out" ] || echo "$out" | head -n 10
done

# tmux reports errors in a config it sources without failing, so the output must be empty;
# the line that runs TPM, which the setup installs, is left out.
tmux_errors() {
  HOME="$1" tmux -L "check$$" -f /dev/null new-session -d \; source-file "$2" \; kill-server 2>&1 |
    grep -v 'tpm/tpm'
}
printf 'set -g status on\nnot-a-command\nset -g not-an-option 1\n' >"$broken/tmux.conf"
[ -n "$(tmux_errors "$broken" "$broken/tmux.conf")" ]
result $? "tmux reports a broken config (the check works)"
out="$(tmux_errors "$fedora_home" "$fedora_home/.config/tmux/tmux.conf")"
[ -z "$out" ]
result $? "tmux accepts tmux.conf"
[ -z "$out" ] || echo "$out" | head -n 10

git config -f git/.gitconfig --list >/dev/null
result $? "git reads .gitconfig"
HOME="$fedora_home" ssh -G -F ssh/.ssh/config example.com </dev/null >/dev/null 2>&1
result $? "ssh reads its config"

udevadm verify --no-style udev/*.rules >/dev/null
result $? "udev accepts the rules"
desktop-file-validate fedora/.local/share/applications/*.desktop kde/.config/autostart/*.desktop
result $? "desktop files are valid"

# Formats without a program here to read them: parsed as what they are.
bad=0
for f in $(git ls-files '*.json' '*.jsonc'); do
  sed 's#^[[:space:]]*//.*##' "$f" | jq -e . >/dev/null 2>&1 || { echo "  not valid JSON: $f"; bad=1; }
done
result "$bad" "all JSON and JSONC files"
bad=0
for f in $(git ls-files '*.yml' '*.yaml'); do
  python3 -c 'import sys, yaml; list(yaml.safe_load_all(open(sys.argv[1])))' "$f" 2>/dev/null || { echo "  not valid YAML: $f"; bad=1; }
done
result "$bad" "all YAML files"
bad=0
for f in $(git ls-files '*.toml'); do
  python3 -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' "$f" 2>/dev/null || { echo "  not valid TOML: $f"; bad=1; }
done
result "$bad" "all TOML files"

[ "$fails" -eq 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
exit "$fails"
CHECKS
