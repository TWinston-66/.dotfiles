# Sourced by Plasma at login, before it starts its services. hyprland.lua copies Hyprland's
# variables into systemd's user environment, and they stay there after logging out of
# Hyprland while anything keeps the user's systemd running (a tmux server, say). Plasma's
# services, which systemd starts, would take them: qt6ct as Qt's platform theme in place of
# Plasma's own, and Hyprland's cursor and instance. So they're cleared from it here; Plasma
# sets its own cursor after, and its own desktop name, which keeps swaync's unit (Hyprland
# only) from starting until then.
systemctl --user unset-environment QT_QPA_PLATFORMTHEME XCURSOR_THEME XCURSOR_SIZE \
  HYPRCURSOR_SIZE HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP
unset QT_QPA_PLATFORMTHEME XCURSOR_THEME XCURSOR_SIZE HYPRCURSOR_SIZE HYPRLAND_INSTANCE_SIGNATURE
