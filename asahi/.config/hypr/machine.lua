-- The MacBook's built-in panel (3024x1890, about 302 mm wide), which has no description
-- to match. Hyprland's automatic 2 left it 1512x945, with Waybar and the rest larger than
-- on the x86 laptop. 1.75 is the scale nearest KDE's 1.7 that divides the panel into
-- whole pixels (1728x1080), and about as dense as the x86 panel at 1.
hl.monitor({
    output   = "eDP-1",
    mode     = "preferred",
    position = "auto",
    scale    = 1.75,
})
