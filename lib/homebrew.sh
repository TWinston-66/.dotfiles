#!/usr/bin/env bash

set -euo pipefail

load_homebrew() {
  if command -v brew >/dev/null 2>&1; then
    return 0
  fi

  [ -x /opt/homebrew/bin/brew ] || return 1
  eval "$(/opt/homebrew/bin/brew shellenv)"
}

install_homebrew() {
  if load_homebrew; then
    log_info "Homebrew already installed"
    return
  fi

  log_step "Installing Homebrew"
  NONINTERACTIVE=1 /bin/bash -c \
    "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

  if ! load_homebrew; then
    log_err "Homebrew installed but brew was not found"
    exit 1
  fi
}

# Upgrades every formula and cask installed. Casks that update themselves (auto_updates)
# are left to do so.
brew_upgrade() {
  log_step "Upgrading Homebrew packages"
  brew update
  brew upgrade
}

brew_bundle() {
  local brewfile="$1"
  log_step "Installing packages from $(basename "$brewfile")"
  brew bundle --verbose --file="$brewfile"
}

# Installs the formulae a package list names (one per line, as dnf_install reads it),
# through brew bundle, which skips what's installed already.
brew_list() {
  local list="$1"
  log_step "Installing packages from $(basename "$list")"
  read_list "$list" | sed 's/.*/brew "&"/' | brew bundle --verbose --file=-
}
