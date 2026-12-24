#!/usr/bin/env bash

set -euo pipefail

# The SSH key lives at the top of the drive labelled DB, which macOS mounts at /Volumes/DB
# and Fedora leaves unmounted until asked. The machine's key is replaced with it (the old
# one kept as id_ed25519.old), and a drive this mounted is unmounted after.
install_ssh_key() {
  local key="$HOME/.ssh/id_ed25519" mount="" mounted=0

  case "$DOTFILES_OS" in
  macos)
    if [ -d /Volumes/DB ]; then mount=/Volumes/DB; fi
    ;;
  fedora)
    if [ -e /dev/disk/by-label/DB ]; then
      mount="$(findmnt -n -o TARGET /dev/disk/by-label/DB | head -n 1 || true)"
      if [ -z "$mount" ]; then
        udisksctl mount --no-user-interaction -b /dev/disk/by-label/DB >/dev/null
        mount="$(findmnt -n -o TARGET /dev/disk/by-label/DB | head -n 1)"
        mounted=1
      fi
    fi
    ;;
  esac

  if [ -z "$mount" ] || [ ! -f "$mount/id_ed25519" ] || [ ! -f "$mount/id_ed25519.pub" ]; then
    log_info "No SSH key found on a drive labelled DB; the SSH key stays as it is"
  elif cmp -s "$mount/id_ed25519" "$key" && cmp -s "$mount/id_ed25519.pub" "$key.pub"; then
    log_info "SSH key already matches the DB drive's"
  else
    log_step "Installing the SSH key from the DB drive"
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    if [ -f "$key" ]; then
      mv -f "$key" "$key.old"
      if [ -f "$key.pub" ]; then mv -f "$key.pub" "$key.pub.old"; fi
      log_info "Previous key kept as $key.old"
    fi
    # exFAT has no permissions, so the copies get ssh's.
    install -m 600 "$mount/id_ed25519" "$key"
    install -m 644 "$mount/id_ed25519.pub" "$key.pub"
    log_info "$(ssh-keygen -l -f "$key.pub")"
  fi

  if [ "$mounted" -eq 1 ]; then
    udisksctl unmount --no-user-interaction -b /dev/disk/by-label/DB >/dev/null || true
  fi
}

# GitHub's host keys, as https://api.github.com/meta publishes them, so the first push over
# SSH from a new machine doesn't stop to ask. Those already known are left alone.
trust_github_host() {
  local known="$HOME/.ssh/known_hosts" line added=0
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  # A last line without a newline would run into the first one added.
  if [ -s "$known" ] && [ -n "$(tail -c 1 "$known")" ]; then echo >>"$known"; fi
  while IFS= read -r line; do
    if ! ssh-keygen -F github.com -f "$known" 2>/dev/null | grep -qF "${line#github.com }"; then
      printf '%s\n' "$line" >>"$known"
      added=1
    fi
  done <<'KEYS'
github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
github.com ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=
github.com ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=
KEYS
  if [ "$added" -eq 1 ]; then log_info "GitHub's SSH host keys added to $known"; fi
}

# The key has a passphrase. macOS keeps it in the keychain once it's been typed, so it's
# asked for once on each Mac. Apple's own ssh-add, since Homebrew's has no keychain.
unlock_ssh_key() {
  local key="$HOME/.ssh/id_ed25519" fingerprint
  if [ "$DOTFILES_OS" != macos ] || [ ! -f "$key" ] || [ ! -f "$key.pub" ]; then return 0; fi
  fingerprint="$(ssh-keygen -l -f "$key.pub" | cut -d' ' -f2)"
  /usr/bin/ssh-add --apple-load-keychain >/dev/null 2>&1 || true
  if /usr/bin/ssh-add -l 2>/dev/null | grep -qF "$fingerprint"; then
    log_info "SSH key already unlocked"
  elif [ -t 0 ]; then
    log_step "Unlocking the SSH key (its passphrase is saved in the keychain)"
    /usr/bin/ssh-add --apple-use-keychain "$key" ||
      log_info "The SSH key stays locked; run: ssh-add --apple-use-keychain $key"
  else
    log_info "The SSH key is locked; run: ssh-add --apple-use-keychain $key"
  fi
}
