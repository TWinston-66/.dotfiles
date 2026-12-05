#!/usr/bin/env bash

set -euo pipefail

DOTFILES_STOW_PACKAGES=(git zsh zed ssh tealdeer sesh starship bat btop lazygit pi ghostty tmux gitmux)

stow_packages() {
    log_step "Stowing dotfiles"

    local backup_dir
    backup_dir="$HOME/.dotfiles-backup/$(date +%Y%m%d%H%M%S)"
    local backed_up=0
    local pkg file rel target resolved
    # Plus the package of files that differ by OS, named after it (macos, fedora), and on
    # Fedora Asahi the asahi package of what differs on that machine, and on Fedora the one
    # for its desktop (kde, hyprland).
    local machine=()
    if [ -n "${DOTFILES_ASAHI:-}" ]; then machine=(asahi); fi
    local packages=("${DOTFILES_STOW_PACKAGES[@]}" "$DOTFILES_OS" "${machine[@]}")
    local platform=("$DOTFILES_OS" "${machine[@]}")
    local unused_desktop=""
    if [ -n "${DOTFILES_DESKTOP:-}" ]; then
        packages+=("$DOTFILES_DESKTOP")
        platform+=("$DOTFILES_DESKTOP")
        case "$DOTFILES_DESKTOP" in kde) unused_desktop=hyprland ;; *) unused_desktop=kde ;; esac
    fi

    for pkg in "${packages[@]}"; do
        while IFS= read -r file; do
            rel="${file#"$DOTFILES_DIR/$pkg/"}"
            target="$HOME/$rel"

            if [ -e "$target" ] || [ -L "$target" ]; then
                resolved="$(realpath "$target" 2>/dev/null || true)"
                case "$resolved" in
                "$DOTFILES_DIR"/* | "$DOTFILES_DIR") continue ;;
                esac

                if [ -L "$target" ]; then
                    log_info "Backing up foreign symlink $target -> $(readlink "$target")"
                else
                    log_info "Backing up existing $target"
                fi
            else
                continue
            fi

            mkdir -p "$backup_dir/$(dirname "$rel")"
            mv "$target" "$backup_dir/$rel"
            backed_up=1
        done < <(find "$DOTFILES_DIR/$pkg" \( -type f -o -type l \))
    done

    if [ "$backed_up" -eq 1 ]; then
        log_info "Pre-existing dotfiles backed up to $backup_dir"
    fi

    # Links from earlier runs to files since moved or deleted in the repo go, rather than
    # stay behind dangling, in every folder any package links into (the other OS's,
    # machine's and desktop's included).
    local dir link
    while IFS= read -r dir; do
        [ -d "$HOME/$dir" ] || continue
        while IFS= read -r link; do
            case "$(readlink "$link")" in
            *"/$(basename "$DOTFILES_DIR")/"*)
                rm "$link"
                log_info "Removed ${link#"$HOME"/}, a link to a file no longer in the repo"
                ;;
            esac
        done < <(find "$HOME/$dir" -maxdepth 1 -xtype l)
    done < <(for pkg in "${DOTFILES_STOW_PACKAGES[@]}" macos fedora asahi kde hyprland; do
        [ -d "$DOTFILES_DIR/$pkg" ] || continue
        (cd "$DOTFILES_DIR/$pkg" && find . -type d)
    done | sort -u)

    # shellcheck disable=SC2174 # $HOME exists, so -m applies to .ssh, as meant
    mkdir -p -m 700 "$HOME/.ssh"

    # --no-folding links each file rather than whole directories, so what apps write next to
    # their config stays out of the repo, and the OS package can add a file to a directory
    # another package also has. The shared packages go first: that turns whole-directory links
    # left by earlier runs into real directories, which stow can't do while adding the OS package.
    # The other desktop's links, from before a switch, go first.
    if [ -n "$unused_desktop" ]; then
        stow --dir="$DOTFILES_DIR" --target="$HOME" --no-folding --delete "$unused_desktop"
    fi
    stow --dir="$DOTFILES_DIR" --target="$HOME" --no-folding --restow "${DOTFILES_STOW_PACKAGES[@]}"
    stow --dir="$DOTFILES_DIR" --target="$HOME" --no-folding --restow "${platform[@]}"
    log_ok "Dotfiles stowed"
}
