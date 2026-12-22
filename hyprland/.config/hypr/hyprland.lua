-- Hyprland, from the example config of Hyprland 0.57.2, with its keybindings as they are.
-- What differs: the programs, what starts with it, Gruvbox Material colours, input set as
-- on KDE and the Mac, and a few binds of its own at the end (under ADDITIONS).
-- https://wiki.hypr.land/configuring/


------------------
---- MONITORS ----
------------------

-- Each monitor at its preferred mode, scaled as Hyprland judges best.
-- See https://wiki.hypr.land/configuring/core/monitors/
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

-- Except where that is too large: the x86 laptop's panel (1920x1200, 340 mm wide) at KDE's
-- scale of 1, in place of Hyprland's 1.5.
hl.monitor({
    output   = "desc:LG Display 0x07A8",
    mode     = "preferred",
    position = "auto",
    scale    = 1,
})

-- And where it is too small: the 32" Samsung 4K, which Hyprland leaves at 1, at 4/3 so it
-- looks like 2880x1620, a little roomier than the 2560x1440 macOS runs it at.
hl.monitor({
    output   = "desc:Samsung Electric Company U32R59x HNAWC03335",
    mode     = "preferred",
    position = "auto",
    scale    = 4 / 3,
})

-- What differs by machine, from the asahi package (the MacBook's panel), if it's linked.
local machine = os.getenv("HOME") .. "/.config/hypr/machine.lua"
if io.open(machine) then dofile(machine) end

-- Closing the lid with another screen plugged in turns the laptop's panel off, moving its
-- workspaces to the other screen, and logind doesn't sleep while docked. Opening the lid,
-- or plugging a screen in or unplugging one, reloads the config, which puts the panel back
-- as the rules above have it, or leaves it off if the lid is shut and another screen is
-- there. The lid's state at a reload comes from ACPI, which the x86 laptop has.
local panel = "eDP-1"
local lidClosed = false
local acpi = io.popen("cat /proc/acpi/button/lid/*/state 2>/dev/null")
if acpi then
    lidClosed = acpi:read("a"):find("closed") ~= nil
    acpi:close()
end

local function otherScreens()
    for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= panel then return true end
    end
    return false
end

local function panelOffIfShut()
    if lidClosed and otherScreens() then
        hl.monitor({ output = panel, disabled = true })
    end
end
panelOffIfShut()

-- With the panel open and another screen plugged in, the workspaces are split between them
-- and stay put: 1-5 on the panel and 6-10 on the other screen (Super+0 is 10), each there
-- from the start, empty or not, so Waybar shows the same five on each screen. Super and a
-- number goes to the screen that workspace is on. With the panel alone, or shut, they come
-- and go on whatever screen there is, as before.
local function splitWorkspaces()
    if lidClosed then return end
    local other = nil
    for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= panel then other = m.name break end
    end
    if not other or not hl.get_monitor(panel) then return end
    for i = 1, 10 do
        hl.workspace_rule({
            workspace  = tostring(i),
            monitor    = i <= 5 and panel or other,
            default    = i == 1 or i == 6,
            persistent = true,
        })
    end
    -- Workspaces already open on the wrong screen move to their own, a moment after the
    -- config has loaded, as dispatchers aren't run while it loads.
    hl.timer(function ()
        for _, w in ipairs(hl.get_workspaces()) do
            local id = w.id
            if id and id >= 1 and id <= 10 then
                local screen = id <= 5 and panel or other
                if not w.monitor or w.monitor.name ~= screen then
                    pcall(hl.dispatch, hl.dsp.workspace.move({ workspace = id, monitor = screen }))
                end
            end
        end
    end, { timeout = 100, type = "oneshot" })
end
splitWorkspaces()

hl.bind("switch:on:Lid Switch", function ()
    lidClosed = true
    panelOffIfShut()
end, { locked = true })
hl.bind("switch:off:Lid Switch", function ()
    lidClosed = false
    hl.exec_cmd("hyprctl reload")
end, { locked = true })
-- Plugging another screen in or unplugging it reloads the config, which turns the panel
-- off if it's shut and splits the workspaces, or stops splitting them, for the screens
-- there are now. The panel itself going off or on (as a reload does) doesn't count.
hl.on("monitor.added", function (m)
    if not m or m.name ~= panel then hl.exec_cmd("hyprctl reload") end
end)
hl.on("monitor.removed", function (m)
    if not m or m.name ~= panel then hl.exec_cmd("hyprctl reload") end
end)


---------------------
---- MY PROGRAMS ----
---------------------

local terminal    = "ghostty"
local fileManager = "dolphin"
-- The menu (Alt+Space): apps first, then what the desktop can do, all of it found by
-- typing (the menu script, in fuzzel).
local menu        = "$HOME/.local/bin/menu"
local browser     = "firefox"


-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/configuring/core/autostart/
-- The systemd user session gets Hyprland's environment, then hyprland-session.target
-- starts graphical-session.target, which the portals and the polkit agent's unit need.
-- One command, so they never start without the environment. swaync starts as its unit, as
-- the first notification would start it through D-Bus anyway, and a second swaync started
-- beside the unit left it failing with "already running". Waybar hosts the system tray,
-- which Tailscale's tray unit waits for.
hl.on("hyprland.start", function ()
    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE QT_QPA_PLATFORMTHEME XCURSOR_THEME XCURSOR_SIZE"
        .. " && systemctl --user start hyprland-session.target"
        .. " && systemctl --user start hyprpolkitagent swaync")
    -- awww draws the wallpaper, and the wallpaper script fades in a new one from
    -- ~/Pictures/Wallpapers each login, once awww is up. By path, as the session's PATH
    -- doesn't have ~/.local/bin, where upstream.sh builds it.
    hl.exec_cmd("$HOME/.local/bin/awww-daemon")
    hl.exec_cmd("$HOME/.local/bin/wallpaper")
    -- playerctld keeps track of which media player was active last, for Waybar's media
    -- island and the media keys.
    hl.exec_cmd("playerctld daemon")
    -- The clipboard history (Super+V): cliphist keeps the last 500 things copied, and
    -- wl-clip-persist keeps the clipboard when the app it was copied from closes.
    hl.exec_cmd("wl-paste --watch cliphist -max-items 500 store")
    hl.exec_cmd("wl-clip-persist --clipboard regular")
    -- Critical notifications at 20%, 10% and 5% battery, before UPower turns it off at 2%.
    hl.exec_cmd("$HOME/.local/bin/battery-warn")
    -- A notification, and a button in Waybar, when the network wants you to sign in to a
    -- captive portal (hotel or café Wi-Fi) before it lets you online.
    hl.exec_cmd("$HOME/.local/bin/captive-portal watch")
    hl.exec_cmd("waybar")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("nm-applet --indicator")
    hl.exec_cmd("blueman-applet")
    hl.exec_cmd("solaar --window=hide")
    -- KDE starts LibrePods from its XDG autostart entry, which Hyprland doesn't read.
    -- LibrePods crashes if no tray host is there when it starts, so it waits for Waybar to
    -- register as one, which comes a moment after Waybar takes the tray's D-Bus name.
    hl.exec_cmd("sh -c 'until busctl --user get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher"
        .. " org.kde.StatusNotifierWatcher IsStatusNotifierHostRegistered 2>/dev/null | grep -q true;"
        .. " do sleep 1; done; exec $HOME/.local/bin/librepods --start-minimized'")
end)


-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/configuring/core/environment-variables/
-- The cursor: Capitaine Cursors in Gruvbox, by Gruvbox Material's author (upstream.sh
-- installs it), dark with a cream outline. Its cream sibling is "Capitaine Cursors
-- (Gruvbox) - White".
hl.env("XCURSOR_THEME", "Capitaine Cursors (Gruvbox)")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
-- Qt apps take their style, colours and icons from qt6ct (qt6ct/qt6ct.conf).
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")


-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Gruvbox Material: the blue accent on the focused window's border, grey on the rest.
-- Refer to https://wiki.hypr.land/configuring/core/config-options/
hl.config({
    general = {
        gaps_in  = 5,
        gaps_out = 10, -- as wide as the gap between two windows (5 on each)

        border_size = 2,

        col = {
            active_border   = { colors = {"rgba(7daea3ff)", "rgba(89b482ff)"}, angle = 45 },
            inactive_border = "rgba(45403dff)",
        },

        -- Set to true to enable resizing windows by clicking and dragging on borders and gaps
        resize_on_border = false,

        -- Please see https://wiki.hypr.land/configuring/extra/tearing/ before you turn this on
        allow_tearing = false,

        layout = "dwindle",
    },

    decoration = {
        rounding       = 10,
        rounding_power = 2,

        -- Change transparency of focused and unfocused windows
        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        -- Windows without the focus are dimmed a little, so the focused one stands out
        -- by more than its border.
        dim_inactive = true,
        dim_strength = 0.1,

        shadow = {
            enabled      = true,
            range        = 4,
            render_power = 3,
            color        = 0xee1a1a1a,
        },

        blur = {
            enabled   = true,
            size      = 3,
            passes    = 1,
            vibrancy  = 0.1696,
        },
    },

    animations = {
        enabled = true,
    },
})

-- Default curves and animations, see https://wiki.hypr.land/configuring/core/animations/
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1}    } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1}    } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}       } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1}    } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}     } })

-- Default springs
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 238.1191, damping = 24.21279333 })

hl.animation({ leaf = "global",        enabled = true,  speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 5.39, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true,  speed = 4.79, spring = "easy" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 4.1,  spring = "easy",         style = "popin 87%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 1.49, bezier = "linear",       style = "popin 87%" })
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 1.73, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 1.46, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true,  speed = 3.03, bezier = "quick" })
hl.animation({ leaf = "layers",        enabled = true,  speed = 3.81, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true,  speed = 4,    bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true,  speed = 1.5,  bezier = "linear",       style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true,  speed = 1.79, bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true,  speed = 1.39, bezier = "almostLinear" })
-- Workspaces slide sideways, as the three-finger swipe moves them, easing out over 0.3s,
-- in place of the example config's fade.
hl.animation({ leaf = "workspaces",    enabled = true,  speed = 3,    bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "workspacesIn",  enabled = true,  speed = 3,    bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "workspacesOut", enabled = true,  speed = 3,    bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "zoomFactor",    enabled = true,  speed = 7,    bezier = "quick" })

-- See https://wiki.hypr.land/configuring/layouts/dwindle-layout/ for more
hl.config({
    dwindle = {
        preserve_split = true, -- You probably want this
    },
})

-- See https://wiki.hypr.land/configuring/layouts/master-layout/ for more
hl.config({
    master = {
        new_status = "master",
    },
})

-- See https://wiki.hypr.land/configuring/layouts/scrolling-layout/ for more
hl.config({
    scrolling = {
        fullscreen_on_one_column = true,
    },
})

----------------
----  MISC  ----
----------------

-- Gruvbox's background, in place of the default wallpapers and logo, until awww fades the
-- wallpaper in.
hl.config({
    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
        background_color        = 0xff282828,
    },
})


----------------
---- LAYERS ----
----------------

hl.config({
    layers = {
        allow_new_top_layers_over_existing_fullscreen = true, -- Set to false to make newly mapped top layers render below existing covering fullscreen window
    },
})


---------------
---- INPUT ----
---------------

-- Held keys repeat after 225 ms, 33 times a second (macOS's InitialKeyRepeat 15 and
-- KeyRepeat 2, as on KDE), and touchpads scroll naturally, as on the Mac, at 0.8 of the default speed.
hl.config({
    input = {
        kb_layout  = "us",
        kb_variant = "",
        kb_model   = "",
        kb_options = "",
        kb_rules   = "",

        repeat_delay = 225,
        repeat_rate  = 33,

        follow_mouse = 1,

        sensitivity = 0, -- -1.0 - 1.0, 0 means no modification.

        touchpad = {
            natural_scroll = true,
            scroll_factor  = 0.8,
        },
    },
})

hl.gesture({
    fingers = 3,
    direction = "horizontal",
    action = "workspace"
})


---------------------
---- KEYBINDINGS ----
---------------------

local mainMod = "SUPER" -- Sets "Windows" key as main modifier

-- Example binds, see https://wiki.hypr.land/configuring/core/binds/ for more
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser))
local closeWindowBind = hl.bind(mainMod .. " + C", hl.dsp.window.close())
-- closeWindowBind:set_enabled(false)
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("$HOME/.local/bin/power-menu")) -- Cancel first
hl.bind(mainMod .. " + F", hl.dsp.exec_cmd(fileManager))
-- Super+V is the clipboard history (under ADDITIONS), so floating moves to Super+Shift+V.
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind("ALT + space", hl.dsp.exec_cmd(menu))
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))    -- dwindle only

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Switch workspaces with mainMod + [0-9]
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key,             hl.dsp.focus({ workspace = i}))
    hl.bind(mainMod .. " + SHIFT + " .. key,     hl.dsp.window.move({ workspace = i }))
end

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Resize the focused window with mainMod + CTRL + arrow keys, held to keep going: a tiled
-- one moves its edge with its neighbour, a floating one grows or shrinks from its corner.
hl.bind(mainMod .. " + CTRL + right", hl.dsp.window.resize({ x = 40,  y = 0,   relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + left",  hl.dsp.window.resize({ x = -40, y = 0,   relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + down",  hl.dsp.window.resize({ x = 0,   y = 40,  relative = true }), { repeating = true })
hl.bind(mainMod .. " + CTRL + up",    hl.dsp.window.resize({ x = 0,   y = -40, relative = true }), { repeating = true })
-- and mainMod + CTRL + R puts its split back to even halves (dwindle only).
hl.bind(mainMod .. " + CTRL + R", hl.dsp.layout("splitratio 1 exact"))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness. Turning the sound up unmutes it, and
-- turning it down to nothing mutes it.
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 && wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- && wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -q 'Volume: 0.00' && wpctl set-mute @DEFAULT_AUDIO_SINK@ 1"), { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%+"),                  { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd("brightnessctl -e4 -n2 set 5%-"),                  { locked = true, repeating = true })

-- Requires playerctl
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })


-------------------
---- ADDITIONS ----
-------------------

-- What the defaults leave out: Print screenshots a region into Satty, to mark up and copy,
-- save to ~/Documents/Screenshots or both; Super+L locks; Super+N opens the notification
-- list, as the bell in Waybar does.
hl.bind("Print",           hl.dsp.exec_cmd("$HOME/.local/bin/screenshot"))
-- Shift+Print records the screen (the record script): pick a region, or click a monitor
-- for all of it, and Shift+Print again (or the red dot in Waybar) stops and saves it.
hl.bind("SHIFT + Print",   hl.dsp.exec_cmd("$HOME/.local/bin/record"))
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("loginctl lock-session"))
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("swaync-client --toggle-panel --skip-wait"))

-- Super+V opens the clipboard history, to put something copied earlier back on the clipboard.
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd("$HOME/.local/bin/clipboard"))

-- Super+Enter fills the screen with the focused window, and again puts it back; Super+Shift
-- and an arrow swaps it with its neighbour that way, as Super and an arrow moves the focus.
hl.bind(mainMod .. " + Return", hl.dsp.window.fullscreen({ action = "toggle", mode = "fullscreen" }))
hl.bind(mainMod .. " + SHIFT + left",  hl.dsp.window.swap({ direction = "left" }))
hl.bind(mainMod .. " + SHIFT + right", hl.dsp.window.swap({ direction = "right" }))
hl.bind(mainMod .. " + SHIFT + up",    hl.dsp.window.swap({ direction = "up" }))
hl.bind(mainMod .. " + SHIFT + down",  hl.dsp.window.swap({ direction = "down" }))

-- Alt+Tab goes back to the window used last, on any workspace, as Cmd+Tab does on the Mac:
-- each further Tab with Alt held goes one further back through the windows, most recent
-- first, and Shift+Tab one forward again. Letting go of Alt ends it, so the next Alt+Tab
-- starts from the window it stopped on.
local switcher = nil -- the windows, most recent first, and how far back, while Alt is held

local function altTab(step)
    return function ()
        if not switcher then
            local windows = {}
            for _, w in ipairs(hl.get_windows()) do
                if w.focus_history_id >= 0 then windows[#windows + 1] = w end
            end
            table.sort(windows, function (a, b) return a.focus_history_id < b.focus_history_id end)
            switcher = { windows = windows, index = 0 }
            local timer
            timer = hl.timer(function ()
                if not hl.is_key_down("Alt_L") and not hl.is_key_down("Alt_R") then
                    timer:set_enabled(false)
                    switcher = nil
                end
            end, { timeout = 50, type = "repeat" })
        end
        local n = #switcher.windows
        if n < 2 then return end
        switcher.index = (switcher.index + step) % n
        pcall(hl.dispatch, hl.dsp.focus({ window = switcher.windows[switcher.index + 1] }))
    end
end
hl.bind("ALT + Tab",         altTab(1))
hl.bind("ALT + SHIFT + Tab", altTab(-1))

-- Caps Lock has Waybar look again whether it's on, for the mark it shows in the actions
-- island while it is. The key still does its job.
hl.bind("Caps_Lock", hl.dsp.exec_cmd("pkill -RTMIN+11 waybar"), { release = true, non_consuming = true, ignore_mods = true, locked = true })


--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- See https://wiki.hypr.land/configuring/core/rules/

-- Satty floats, centred, over what was screenshotted, rather than tiling beside it.
hl.window_rule({
    name   = "float-satty",
    match  = { class = "^com\\.gabm\\.satty$" },
    float  = true,
    center = true,
})

-- Small windows that are only ever opened for a moment float, centred, at a size that suits
-- them, rather than tiling to half the screen: the sound mixer, Bluetooth and network
-- settings, Solaar, and the file pickers apps open through the portal or on their own.
hl.window_rule({
    name   = "float-utilities",
    match  = { class = "^(org\\.pulseaudio\\.pavucontrol|\\.?blueman-manager.*|nm-connection-editor|solaar)$" },
    float  = true,
    center = true,
    size   = { "monitor_w * 0.45", "monitor_h * 0.55" },
})

hl.window_rule({
    name   = "float-file-pickers",
    match  = { class = "^xdg-desktop-portal-gtk$" },
    float  = true,
    center = true,
    size   = { "monitor_w * 0.55", "monitor_h * 0.65" },
})

hl.window_rule({
    name   = "float-dialogs",
    match  = { title = "^(Open|Open File|Open Files|Open Folder|Save|Save As|Save File|Choose Files?|Select Folder|File Upload)…?$" },
    float  = true,
    center = true,
})

-- Firefox's picture-in-picture video stays in the bottom-right corner, on every workspace,
-- a quarter of the screen wide and keeping its shape as it's resized.
hl.window_rule({
    name  = "pip",
    match = { title = "^Picture-in-Picture$" },
    float = true,
    pin   = true,
    size  = { "monitor_w * 0.25", "monitor_w * 0.25 * 9 / 16" },
    move  = { "monitor_w - window_w - 20", "monitor_h - window_h - 20" },
    keep_aspect_ratio = true,
})

-- Trilium scrolls faster than other apps, so its touchpad speed is lower still. This
-- replaces the scroll_factor set under input, rather than multiplying it.
hl.window_rule({
    name  = "trilium-scroll",
    match = { class = "^trilium$" },
    scroll_touchpad = 0.6,
})

local suppressMaximizeRule = hl.window_rule({
    -- Ignore maximize requests from all apps. You'll probably like this.
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})
-- suppressMaximizeRule:set_enabled(false)

hl.window_rule({
    -- Fix some dragging issues with XWayland
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- Hyprland-run windowrule
hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = "20 monitor_h-120",
    float = true,
})
