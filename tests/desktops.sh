#!/usr/bin/env bash

# Tests installing both desktops (lib/desktop.sh) in a rootless podman container made to
# look like Fedora KDE: its groups, its identity package, Plasma's login screen as the
# display manager and packages/fedora.txt (without TeX Live, which is only big). The image
# is built once and reused; pass --rebuild to build it again. Nothing on the host changes.

set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE=dotfiles-test-kde
FEDORA="${FEDORA_VERSION:-44}"

if [ "${1:-}" = --rebuild ] || ! podman image exists "$IMAGE"; then
  ctx="$(mktemp -d)"
  trap 'rm -rf "$ctx"' EXIT
  cat "$DOTFILES_DIR/packages/common.txt" "$DOTFILES_DIR/packages/fedora.txt" |
    sed 's/#.*//; s/[[:space:]]//g' | grep . |
    grep -v -x -e texlive-scheme-full >"$ctx/pkgs.txt"
  cat >"$ctx/Containerfile" <<CONTAINERFILE
FROM registry.fedoraproject.org/fedora:$FEDORA
RUN dnf install -y dnf5-plugins && \
    dnf group install -y kde-desktop kde-apps kde-media kde-pim && \
    dnf swap -y fedora-release-identity-container fedora-release-identity-kde-desktop && \
    systemctl enable plasmalogin && \
    dnf copr enable -y atim/gping && dnf copr enable -y scottames/ghostty && \
    dnf clean all
COPY pkgs.txt /pkgs.txt
RUN dnf install -y --skip-unavailable \$(cat /pkgs.txt) && dnf clean all
CONTAINERFILE
  echo "Building $IMAGE (Fedora $FEDORA with KDE; takes a while the first time)"
  if ! podman build -t "$IMAGE" "$ctx" >"$ctx/build.log" 2>&1; then
    tail -n 30 "$ctx/build.log"
    exit 1
  fi
fi

# Downloads are kept in a volume, so later runs fetch only what's new since. The repo is
# mounted read-only with a shared SELinux label (z, not Z), so other tests' containers can
# mount it at the same time.
podman run --rm -v "$DOTFILES_DIR":/dotfiles:ro,z -v dotfiles-test-dnf-cache:/var/cache/libdnf5:z \
  "$IMAGE" bash -c 'echo keepcache=True >>/etc/dnf/dnf.conf && exec bash /dotfiles/tests/desktops-inner.sh'

