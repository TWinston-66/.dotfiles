# Login shells only. Each folder joins PATH only where it exists, so Fedora skips them.

# The following lines were added by Docker Desktop to add commands to your PATH.
# (Kept with its markers so Docker Desktop sees them and doesn't add them again.)
[ -d "$HOME/.docker/bin" ] && export PATH="$PATH:$HOME/.docker/bin"
# End of Docker Desktop section.

# Google Antigravity ACP server (for Trilium Notes)
[ -d "$HOME/.local/share/antigravity-acp" ] && export PATH="$PATH:$HOME/.local/share/antigravity-acp"
