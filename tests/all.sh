#!/usr/bin/env bash

# Runs every test at the same time, each into a log of its own, and says which passed. A
# failed test's log is shown in full. Arguments (--rebuild) go to the tests in containers.

set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
logs="$(mktemp -d)"
tests=(scripts stow check-configs desktops)

declare -A pids
for t in "${tests[@]}"; do
  case "$t" in check-configs | desktops) args=("$@") ;; *) args=() ;; esac
  bash "$DOTFILES_DIR/tests/$t.sh" "${args[@]}" >"$logs/$t.log" 2>&1 &
  pids[$t]=$!
done

failed=()
for t in "${tests[@]}"; do
  if wait "${pids[$t]}"; then
    echo "PASS  $t ($(grep -c '^PASS' "$logs/$t.log") checks)"
  else
    echo "FAIL  $t"
    failed+=("$t")
  fi
done

for t in "${failed[@]}"; do
  echo
  echo "======== $t ========"
  cat "$logs/$t.log"
done
echo
echo "Logs: $logs"
[ "${#failed[@]}" -eq 0 ]
