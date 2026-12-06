#!/usr/bin/env bash

# Lints the scripts with ShellCheck and checks the Hyprland package's configs with the
# programs that read them, Hyprland itself included, in a rootless podman container with
# Hyprland from the setup's COPR. Pass --rebuild to build the image again.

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
RUN dnf install -y dnf5-plugins && dnf copr enable -y $COPR && \
    dnf install -y hyprland hypridle hyprlock hyprpaper fuzzel ShellCheck lua jq gcc && dnf clean all
# hyprlock aborts when it finds no Wayland display, and the host's systemd-coredump records
# crashes from containers too, which Plasma then reports. Loaded into the hypr* tools below,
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

# Unprivileged, since Hyprland refuses to run as root.
podman run --rm -i --user 1000:1000 --userns=keep-id -v "$DOTFILES_DIR":/dotfiles:ro,Z \
  -e HOME=/dotfiles/hyprland -e XDG_RUNTIME_DIR=/tmp "$IMAGE" bash -s <<'CHECKS'
cd /dotfiles
fails=0
result() { if [ "$1" -eq 0 ]; then echo "PASS  $2"; else echo "FAIL  $2"; fails=$((fails + 1)); fi; }

# SC2034: variables set in lib/ and read in dotfiles.sh, which ShellCheck sees one file at a time.
shellcheck -x -s bash -S warning -e SC2034 dotfiles.sh bootstrap.sh lib/*.sh tests/*.sh hyprland/.local/bin/* greetd/*
result $? "ShellCheck"

luac -p hyprland/.config/hypr/hyprland.lua
result $? "hyprland.lua is valid Lua"

out="$(Hyprland --verify-config 2>&1)"
grep -qx "config ok" <<<"$out"
result $? "Hyprland accepts hyprland.lua"
grep -qx "config ok" <<<"$out" || sed -n '/Config parsing result/,$p' <<<"$out"

sed 's#^[[:space:]]*//.*##' hyprland/.config/waybar/config.jsonc | jq -e . >/dev/null
result $? "Waybar's config is valid JSON"

fuzzel --check-config
result $? "fuzzel accepts fuzzel.ini"

fuzzel --check-config --config hyprland/.config/fuzzel/menu.ini
result $? "fuzzel accepts menu.ini"

# These read their configs before connecting to Wayland, which isn't there, and report
# errors first.
for prog in hypridle hyprlock hyprpaper; do
  out="$(LD_PRELOAD=/usr/local/lib64/noabort.so timeout 5 "$prog" 2>&1)"
  ! grep -q "Config has errors" <<<"$out"
  result $? "$prog accepts $prog.conf"
  grep -A3 "Config has errors" <<<"$out" || true
done
jq -e . hyprland/.config/swaync/config.json >/dev/null
result $? "swaync's config is valid JSON"

[ "$fails" -eq 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
exit "$fails"
CHECKS
