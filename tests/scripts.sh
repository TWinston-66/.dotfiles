#!/usr/bin/env bash

# Tests what the Waybar scripts do, with stand-ins for the programs they talk to (nmcli,
# tailscale, firefox, dnf, flatpak, systemd-inhibit, notify-send, pkill), put first on PATH
# in a throwaway HOME. Each stand-in records how it was called, so the tests check what the
# scripts asked for; nothing outside the temporary HOME is touched. Needs only bash and jq.

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$DOTFILES_DIR/hyprland/.local/bin"
HOME="$(mktemp -d)"
export HOME XDG_RUNTIME_DIR="$HOME/run" XDG_STATE_HOME="$HOME/state"
trap 'rm -rf "$HOME"' EXIT
mkdir -p "$XDG_RUNTIME_DIR" "$HOME/stubs"
export PATH="$HOME/stubs:$PATH"
calls="$HOME/calls" # every stand-in's arguments, a line each
: >"$calls"

fails=0
check() {
  if eval "$2"; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi
}
called() { grep -qxF -- "$1" "$calls"; }
stub() { # stub <name> <body>: a stand-in that records its arguments, then runs the body.
  printf '#!/usr/bin/env bash\necho "%s $*" >>"%s"\n%s\n' "$1" "$calls" "$2" >"$HOME/stubs/$1"
  chmod +x "$HOME/stubs/$1"
}
json() { jq -e . >/dev/null 2>&1 <<<"$1"; }

stub notify-send ''
stub pkill ''

echo "-- captive-portal"
# NetworkManager's connectivity comes from a file the tests set; "connectivity check" says
# the portal is gone, and "monitor" sends one change and ends, so the watcher stops.
stub nmcli 'case "$*" in
  *CONNECTIVITY*) cat "$HOME/connectivity" ;;
  *"connectivity check"*) echo full ;;
  *NAME*) echo "CU Guest" ;;
  monitor*) sleep 0.5; echo full > "$HOME/connectivity"; echo "changed" ;;
esac'
stub tailscale 'case "$1" in status) cat "$HOME/tailscale-status" ;; esac'
stub firefox 'for a; do case "$a" in --profile) ;; */captive-portal-firefox.*) cp "$a/user.js" "$HOME/user.js" ;; esac; done'
exit_node='{"ExitNodeStatus": {"ID": "n1", "Online": true, "TailscaleIPs": ["100.99.135.32/32", "fd7a::1/128"]}}'

echo portal >"$HOME/connectivity"
out="$("$BIN/captive-portal" status)"
check "status shows the sign-in button behind a portal" \
  'json "$out" && [ "$(jq -r .class <<<"$out")" = portal ] && jq -r .tooltip <<<"$out" | grep -q "CU Guest"'
echo full >"$HOME/connectivity"
check "status shows nothing when online" '[ "$(jq -r .text <<<"$("$BIN/captive-portal" status)")" = "" ]'

echo "$exit_node" >"$HOME/tailscale-status"
: >"$calls"
"$BIN/captive-portal" open
check "open turns the exit node off" 'called "tailscale set --exit-node="'
check "open keeps the exit node to turn back on" \
  '[ "$(cat "$XDG_STATE_HOME/captive-portal-exit-node")" = 100.99.135.32 ]'
check "open uses a profile without HTTPS-Only" 'grep -qF "\"dom.security.https_only_mode\", false" "$HOME/user.js"'
check "open goes to a plain-HTTP address" 'grep -qE "^firefox --profile [^ ]+ --no-remote http://" "$calls"'
check "the throwaway profile is removed after" '[ -z "$(ls -d "$XDG_RUNTIME_DIR"/captive-portal-firefox.* 2>/dev/null)" ]'
: >"$calls"
"$BIN/captive-portal" open
check "open again leaves the kept exit node alone" \
  '! grep -q "tailscale set" "$calls" && [ "$(cat "$XDG_STATE_HOME/captive-portal-exit-node")" = 100.99.135.32 ]'
rm -f "$XDG_STATE_HOME/captive-portal-exit-node"

# The watcher: a portal when it starts, then online once "monitor" reports a change.
echo portal >"$HOME/connectivity"
: >"$calls"
timeout 10 "$BIN/captive-portal" watch
sleep 0.2 # its notifications, in the background
check "watch turns the exit node off behind a portal" 'called "tailscale set --exit-node="'
check "watch turns the exit node back on once online" 'called "tailscale set --exit-node=100.99.135.32"'
check "watch forgets the exit node once it's back on" '[ ! -e "$XDG_STATE_HOME/captive-portal-exit-node" ]'
check "watch tells Waybar (signal 13)" 'called "pkill -RTMIN+13 -x waybar"'
check "watch offers the sign-in page" 'grep -q "^notify-send .*--action=open=Sign in" "$calls"'

echo '{"ExitNodeStatus": null}' >"$HOME/tailscale-status"
echo portal >"$HOME/connectivity"
: >"$calls"
timeout 10 "$BIN/captive-portal" watch
check "without an exit node, Tailscale is left alone" '! grep -q "tailscale set" "$calls"'

flock -n "$XDG_RUNTIME_DIR/captive-portal.lock" sleep 30 &
holder=$!
sleep 0.2
echo portal >"$HOME/connectivity"
: >"$calls"
timeout 5 "$BIN/captive-portal" watch
check "a second watcher leaves it to the first" '! grep -q "^nmcli monitor" "$calls"'
kill "$holder" 2>/dev/null || true

echo "-- updates"
stub dnf 'cat "$HOME/dnf-updates"; [ -s "$HOME/dnf-updates" ] && exit 100 || exit 0'
stub flatpak 'cat "$HOME/flatpak-updates"'
printf 'kernel.x86_64  6.18.1-200.fc44  updates\nkernel-core.x86_64  6.18.1-200.fc44  updates\nzsh.x86_64  5.9-20.fc44  updates\nObsoleting packages\nold.x86_64  1-1  updates\n' >"$HOME/dnf-updates"
printf 'Mesa\nMesa\nFreedesktop Platform\n' >"$HOME/flatpak-updates"
out="$("$BIN/updates")"
check "updates counts dnf's and Flatpak's, each once" 'json "$out" && [ "$(jq -r .text <<<"$out")" = "󰚰 6" ]'
check "updates lists them when hovered" 'jq -r .tooltip <<<"$out" | grep -q "dnf: 4" && jq -r .tooltip <<<"$out" | grep -q "Flatpak: 2"'
: >"$HOME/dnf-updates"
: >"$HOME/flatpak-updates"
check "updates shows nothing when there are none" '[ "$(jq -r .text <<<"$("$BIN/updates")")" = "" ]'
: >"$calls"
"$BIN/updates" >/dev/null
check "updates reads dnf's metadata without downloading" 'grep -q "^dnf check-update .*--cacheonly" "$calls"'

echo "-- stay-awake"
# The inhibitor is a file while it's on; pgrep and pkill look for it and remove it.
stub setsid 'shift; "$@"'
stub systemd-inhibit 'touch "$HOME/inhibited"'
stub pgrep '[ -e "$HOME/inhibited" ]'
stub pkill 'case "$*" in *systemd-inhibit*) rm -f "$HOME/inhibited" ;; esac'
out="$("$BIN/stay-awake")"
check "the cup is empty while it's off" 'json "$out" && [ "$(jq -r .class <<<"$out")" = deactivated ]'
: >"$calls"
"$BIN/stay-awake" toggle
check "toggle turns it on, with an idle inhibitor" '[ -e "$HOME/inhibited" ] && grep -q "^systemd-inhibit --what=idle " "$calls"'
check "toggle tells Waybar (signal 14)" 'called "pkill -RTMIN+14 -x waybar"'
check "the cup is full while it's on" '[ "$(jq -r .class <<<"$("$BIN/stay-awake")")" = activated ]'
"$BIN/stay-awake" on
check "on, when it's on already, starts no second inhibitor" '[ "$(grep -c "^systemd-inhibit" "$calls")" -eq 1 ]'
"$BIN/stay-awake" toggle
check "toggle turns it off again" '[ ! -e "$HOME/inhibited" ]'
check "an unknown argument fails" '! "$BIN/stay-awake" sideways 2>/dev/null'

echo "-- menu"
# fuzzel counts the entry named in $HOME/pick once more, as picking it does; for a list
# (--dmenu) it prints the first row's number. Picked commands are recorded, not run.
stub pgrep 'exit 1'
stub swaync-client ''
stub busctl "echo 's \"balanced\"'"
stub setsid ''
stub fuzzel 'case "$*" in *--dmenu*) cat >/dev/null; echo 0; exit ;; *--cache*) ;; *) exit ;; esac
while [ "$1" != --cache ]; do shift; done
id="$(cat "$HOME/pick")"
case "$id" in *" "*) id="› $id"; id="$(basename "$(grep -lF "${id// /$(printf "\u00a0")}" "${XDG_DATA_DIRS%%:*}"/applications/*.desktop)")" ;; esac
[ -n "$id" ] || exit 1
awk -F"|" -v id="$id" "\$1 == id { \$2++; found = 1 } { print \$1 \"|\" \$2 } END { if (!found) print id \"|1\" }" "$2" >"$2.new"
mv "$2.new" "$2"'
export XDG_CACHE_HOME="$HOME/cache"
mkdir -p "$XDG_CACHE_HOME"
pick() { : >"$calls"; echo "$1" >"$HOME/pick"; "$BIN/menu"; }
echo "org.example.App.desktop|2" >"$XDG_CACHE_HOME/fuzzel"
pick org.example.App.desktop
check "opening an app counts in the launcher's counts, without the menu's own entries" \
  '[ "$(cat "$XDG_CACHE_HOME/fuzzel")" = "org.example.App.desktop|3" ]'
check "opening an app runs nothing else" '! grep -q "^setsid" "$calls"'
pick "Sound mixer"
check "picking something in a kind runs it" 'called "setsid -f sh -c pavucontrol"'
pick menu-0.desktop
check "picking Apps opens the launcher" 'called "fuzzel --config $HOME/.config/fuzzel/fuzzel.ini"'
pick menu-1.desktop
check "picking a kind opens its list" 'grep -q "^fuzzel --dmenu .*Capture" "$calls" && called "setsid -f sh -c $HOME/.local/bin/screenshot"'
pick ""
check "Escape does nothing" '! grep -q "^setsid" "$calls"'
check "the launcher's counts are kept throughout" '[ "$(cat "$XDG_CACHE_HOME/fuzzel")" = "org.example.App.desktop|3" ]'

[ "$fails" -eq 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
exit "$fails"
