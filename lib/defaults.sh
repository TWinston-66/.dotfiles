#!/usr/bin/env bash

set -euo pipefail

osascript -e 'tell application "System Settings" to quit' >/dev/null 2>&1 || true

UNIVERSALACCESS_WRITABLE=0
if defaults write com.apple.universalaccess _dotfiles_probe -bool true 2>/dev/null; then
  UNIVERSALACCESS_WRITABLE=1
  defaults delete com.apple.universalaccess _dotfiles_probe 2>/dev/null || true
else
  echo "WARNING: com.apple.universalaccess is not writable — Accessibility settings" >&2
  echo "         will be skipped. Grant Full Disk Access to this terminal in" >&2
  echo "         System Settings > Privacy & Security > Full Disk Access, then re-run." >&2
fi

# No startup chime. Apple Silicon reads StartupMute; the old SystemAudioVolume does nothing there.
sudo nvram StartupMute=%01

### APPEARANCE ###
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'
defaults write NSGlobalDomain AppleIconAppearanceTheme -string "RegularDark" # Icon & widget style: Dark
# Gruvbox Material's blue accent. macOS offers only fixed accents, and Blue (4) is the nearest;
# the selection highlight takes any colour, so it is the theme's own #7daea3.
defaults write NSGlobalDomain AppleAccentColor -int 4
defaults write NSGlobalDomain AppleHighlightColor -string "0.490196 0.682353 0.639216 Other"

#### NSGlobal ###
defaults write NSGlobalDomain ApplePressAndHoldEnabled -bool false
defaults write NSGlobalDomain KeyRepeat -int 2 # fast repeat
defaults write NSGlobalDomain InitialKeyRepeat -int 15 # slow delay
defaults write NSGlobalDomain NSAutomaticCapitalizationEnabled -bool false
defaults write NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled -bool false
defaults write NSGlobalDomain AppleKeyboardUIMode -int 3 # Tab through all controls

defaults write NSGlobalDomain AppleShowScrollBars -string "Always"
defaults write NSGlobalDomain NSTableViewDefaultSizeMode -int 2 # medium sidebar icons
defaults write NSGlobalDomain AppleWindowTabbingMode -string "always" # tabs, not windows
defaults write NSGlobalDomain NSDocumentSaveNewDocumentsToCloud -bool false

# Strip window animation latency
defaults write NSGlobalDomain NSAutomaticWindowAnimationsEnabled -bool false
defaults write NSGlobalDomain NSWindowResizeTime -float 0.001
defaults write NSGlobalDomain NSUseAnimatedFocusRing -bool false
defaults write NSGlobalDomain NSScrollAnimationEnabled -bool false

### TRACKPAD / MOUSE ###
defaults write NSGlobalDomain com.apple.swipescrolldirection -bool true # natural scrolling

# Tap to click (built-in + bluetooth trackpad, and login window)
defaults write com.apple.AppleMultitouchTrackpad Clicking -bool true
defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking -bool true
defaults write NSGlobalDomain com.apple.mouse.tapBehavior -int 1
defaults -currentHost write NSGlobalDomain com.apple.mouse.tapBehavior -int 1

# Three-finger drag
defaults write com.apple.AppleMultitouchTrackpad TrackpadThreeFingerDrag -bool true
defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadThreeFingerDrag -bool true

# Disable force click / haptic look-up
defaults write NSGlobalDomain com.apple.trackpad.forceClick -bool false

# Tracking and scroll speed
defaults write NSGlobalDomain com.apple.trackpad.scaling -float 1.5
defaults write NSGlobalDomain com.apple.mouse.scaling -float 1.5
defaults write NSGlobalDomain com.apple.scrollwheel.scaling -float 0.5

# Two-finger secondary click, corner click off (both trackpad domains)
defaults write com.apple.AppleMultitouchTrackpad TrackpadRightClick -bool true
defaults write com.apple.AppleMultitouchTrackpad TrackpadCornerSecondaryClick -int 0
defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadRightClick -bool true
defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadCornerSecondaryClick -int 0
defaults -currentHost write NSGlobalDomain com.apple.trackpad.enableSecondaryClick -bool true
defaults -currentHost write NSGlobalDomain com.apple.trackpad.trackpadCornerClickBehavior -int 0

# Three-finger swipe is taken by drag, so Spaces move to four fingers
defaults write com.apple.AppleMultitouchTrackpad TrackpadThreeFingerHorizSwipeGesture -int 0
defaults write com.apple.AppleMultitouchTrackpad TrackpadFourFingerHorizSwipeGesture -int 2
defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadThreeFingerHorizSwipeGesture -int 0
defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad TrackpadFourFingerHorizSwipeGesture -int 2

# Ctrl+scroll to zoom the screen (262144 = Control)
if [ "$UNIVERSALACCESS_WRITABLE" -eq 1 ]; then
  defaults write com.apple.universalaccess closeViewScrollWheelToggle -bool true
  defaults write com.apple.universalaccess HIDScrollZoomModifierMask -int 262144
  defaults write com.apple.universalaccess closeViewZoomFollowsFocus -bool true
fi

### WINDOW MANAGEMENT ###
# Dragging a window to a screen edge tiles it, and to the menu bar fills the screen
defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool true
defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool true
defaults write com.apple.WindowManager EnableTilingOptionAccelerator -bool false
defaults write com.apple.WindowManager EnableTiledWindowMargins -bool false

# Tiling shortcuts (Keyboard Shortcuts > Windows in System Settings), on the keys Rectangle had,
# but for fill and return to previous size: those were Return and Delete, which do nothing here.
# Arguments: hotkey ID, character (65535 = none), key code, modifiers. Modifiers add up:
# Shift 0x20000, Control 0x40000, Option 0x80000, Command 0x100000, and 0x800000 for arrow keys.
_hotkey() {
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add "$1" \
    "<dict><key>enabled</key><true/><key>value</key><dict><key>type</key><string>standard</string><key>parameters</key><array><integer>$2</integer><integer>$3</integer><integer>$(($4))</integer></array></dict></dict>"
}
_hotkey 237 102 3 0xC0000       # fill: Ctrl-Opt-F
_hotkey 238 99 8 0x180000       # center: Opt-Cmd-C
_hotkey 239 114 15 0xC0000      # return to previous size: Ctrl-Opt-R
_hotkey 240 65535 123 0x8C0000  # left half: Ctrl-Opt-Left
_hotkey 241 65535 124 0x8C0000  # right half: Ctrl-Opt-Right
_hotkey 242 65535 126 0x8C0000  # top half: Ctrl-Opt-Up
_hotkey 243 65535 125 0x8C0000  # bottom half: Ctrl-Opt-Down
_hotkey 244 65535 123 0x8E0000  # top left: Ctrl-Opt-Shift-Left
_hotkey 245 65535 124 0x8E0000  # top right: Ctrl-Opt-Shift-Right
_hotkey 246 65535 126 0x8E0000  # bottom left: Ctrl-Opt-Shift-Up
_hotkey 247 65535 125 0x8E0000  # bottom right: Ctrl-Opt-Shift-Down
unset -f _hotkey
# Off: macOS's hidden "arrange" shortcuts, which hold Ctrl-Opt-Shift-arrows by default
for _id in 252 253 254 255; do
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add "$_id" "<dict><key>enabled</key><false/></dict>"
done
unset _id
# Apply the shortcuts without logging out
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u || true

# Clicking the wallpaper moves windows aside to show the desktop
defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool true

# Stage Manager off
defaults write com.apple.WindowManager GloballyEnabled -bool false
defaults write com.apple.WindowManager AutoHide -bool false

# No desktop icons or desktop folder, but widgets stay
defaults write com.apple.WindowManager StandardHideDesktopIcons -bool true
defaults write com.apple.WindowManager StandardHideWidgets -bool false
defaults write com.apple.finder CreateDesktop -bool false

### MISSION CONTROL ###
defaults write com.apple.dock expose-group-apps -bool false # flat grid, not per-app stacks
defaults write com.apple.dock mru-spaces -bool false # don't reorder Spaces
defaults write com.apple.dock appswitcher-all-displays -bool true

### SAVE/PRINT ###
defaults write NSGlobalDomain NSNavPanelExpandedStateForSaveMode -bool true
defaults write NSGlobalDomain PMPrintingExpandedStateForPrint -bool true

### FINDER ###
defaults write com.apple.finder AppleShowAllFiles -bool true # show dotfiles in Finder
defaults write NSGlobalDomain AppleShowAllExtensions -bool true # Show extensions
defaults write com.apple.finder ShowPathbar -bool true
defaults write com.apple.finder ShowStatusBar -bool true
defaults write com.apple.finder FXPreferredViewStyle -string "icnv" # icon view default
defaults write com.apple.finder _FXSortFoldersFirst -bool true
defaults write com.apple.finder FXDefaultSearchScope -string "SCcf" # search current dir
defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false
defaults write com.apple.finder _FXShowPosixPathInTitle -bool true # show posix path
defaults write com.apple.finder FXRemoveOldTrashItems -bool true # auto-empty after 30 days

# New windows open to Home
defaults write com.apple.finder NewWindowTarget -string "PfHm"
defaults write com.apple.finder NewWindowTargetPath -string "file://$HOME/"

# Don't scatter .DS_Store on network/USB volumes
defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true
defaults write com.apple.desktopservices DSDontWriteUSBStores -bool true

# Expand File Info panes by default
defaults write com.apple.finder FXInfoPanesExpanded -dict General -bool true OpenWith -bool true Privileges -bool true

# Spring-loading, no delay
defaults write NSGlobalDomain com.apple.springing.enabled -bool true
defaults write NSGlobalDomain com.apple.springing.delay -float 0

# AirDrop over ethernet / thunderbolt, not just Wi-Fi
defaults write com.apple.NetworkBrowser BrowseAllInterfaces -bool true

# Show ~/Library
chflags nohidden "$HOME/Library" || true

### SCREENSHOTS ###
mkdir -p "$HOME/Documents/Screenshots"
# macOS reads a folder for each of screenshots and recordings; the old "location" key is ignored
defaults write com.apple.screencapture location-screenshot -string "$HOME/Documents/Screenshots"
defaults write com.apple.screencapture location-screenrecording -string "$HOME/Documents/Screenshots"
defaults write com.apple.screencapture target-screenshot -string "file"
defaults write com.apple.screencapture target-screenrecording -string "file"
defaults delete com.apple.screencapture location 2>/dev/null || true
defaults write com.apple.screencapture type -string "png"
defaults write com.apple.screencapture name -string "shot"
defaults write com.apple.screencapture include-date -bool true

### MENU BAR / CONTROL CENTER ###
defaults write NSGlobalDomain AppleICUForce24HourTime -bool true # the clock follows the system time format
defaults write com.apple.menuextra.clock ShowAMPM -bool false
defaults write com.apple.menuextra.clock ShowDate -int 1
defaults write com.apple.menuextra.clock ShowDayOfWeek -bool true
defaults write com.apple.menuextra.clock ShowSeconds -bool false

defaults write com.apple.controlcenter BatteryShowPercentage -bool true


defaults write com.apple.controlcenter "NSStatusItem VisibleCC Battery"    -bool true
defaults write com.apple.controlcenter "NSStatusItem VisibleCC WiFi"       -bool true
defaults write com.apple.controlcenter "NSStatusItem VisibleCC Sound"      -bool true
defaults write com.apple.controlcenter "NSStatusItem VisibleCC Bluetooth"  -bool true
defaults write com.apple.controlcenter "NSStatusItem VisibleCC FocusModes" -bool false
defaults write com.apple.controlcenter "NSStatusItem VisibleCC NowPlaying" -bool false
defaults write com.apple.Siri StatusMenuVisible -bool false
defaults -currentHost write com.apple.controlcenter Weather -int 2

#### DOCK ####
defaults write com.apple.dock orientation -string "bottom"
defaults write com.apple.dock mineffect -string "genie"
defaults write com.apple.dock minimize-to-application -bool true
defaults write com.apple.dock tilesize -int 48
defaults write com.apple.dock magnification -bool false
defaults write com.apple.dock show-recents -bool false
defaults write com.apple.dock launchanim -bool true
defaults write com.apple.dock no-bouncing -bool true
defaults write com.apple.dock showhidden -bool true # hidden apps appear translucent
defaults write com.apple.dock show-process-indicators -bool true
defaults write com.apple.dock scroll-to-open -bool true
defaults write com.apple.dock enable-spring-load-actions-on-all-items -bool true
defaults write com.apple.dock expose-animation-duration -float 0.12

defaults write com.apple.dock autohide -bool false # always visible

# Disable all hot corners
for _c in tl tr bl br; do
  defaults write com.apple.dock "wvous-${_c}-corner" -int 1
  defaults write com.apple.dock "wvous-${_c}-modifier" -int 0
done
unset _c

if command -v dockutil >/dev/null 2>&1; then
  _dock_apps=(
    "/Applications/Firefox.app"
    "/System/Applications/Messages.app"
    "/System/Applications/Mail.app"
    "/System/Applications/Reminders.app"
    "/Applications/Trilium Notes.app"
    "/System/Applications/Calendar.app"
    "/Applications/Ghostty.app"
    "/Applications/Zed.app"
    "/Applications/VSCodium.app"
    "/Applications/Xcode.app"
    "/Applications/LightCraft.app"
    "/System/Applications/iPhone Mirroring.app"
    "/Applications/SomaFM.app" # iOS app — App Store only, mas can't install it
    "/System/Applications/Passwords.app"
    "/Applications/Cryptomator.app"
    "/System/Applications/System Settings.app"
    "/System/Applications/Utilities/Activity Monitor.app"
    "/Applications/OnyX.app"
    "/System/Applications/Siri AI.app"
    "/Applications/Claude.app"
    "/Applications/Claude Duet.app"
    "/Applications/Gemini.app"
  )

  dockutil --remove all --no-restart >/dev/null 2>&1 || true
  for _app in "${_dock_apps[@]}"; do
    [ -e "$_app" ] || continue
    dockutil --add "$_app" --no-restart >/dev/null 2>&1 || true
  done
  if [ -d "$HOME/Documents/Projects" ]; then
    dockutil --add "$HOME/Documents/Projects" --view grid --display folder --sort datemodified --no-restart >/dev/null 2>&1 || true
  fi
  unset _dock_apps _app
else
  echo "NOTE: dockutil not installed — skipping Dock contents (see packages/Brewfile)" >&2
fi

### PRIVACY ###
defaults write com.apple.AdLib allowApplePersonalizedAdvertising -bool false
defaults write com.apple.AdLib allowIdentifierForAdvertising -bool true

### TIME MACHINE ###
defaults write com.apple.TimeMachine DoNotOfferNewDisksForBackup -bool true

if command -v defaultbrowser >/dev/null 2>&1; then
  if ! defaultbrowser 2>/dev/null | grep -q '^\* firefox'; then
    echo "NOTE: confirm the default browser dialog that is about to appear" >&2
    defaultbrowser firefox || true
  fi
else
  echo "NOTE: defaultbrowser not installed — skipping default browser (see packages/Brewfile)" >&2
fi

### SKIM ###
# Live LaTeX preview: reload on change, Cmd-Shift-click jumps back to Zed (synctex)
defaults write net.sourceforge.skim-app.skim SKAutoReloadFileUpdate -bool true
defaults write net.sourceforge.skim-app.skim SKTeXEditorPreset -string ""
defaults write net.sourceforge.skim-app.skim SKTeXEditorCommand -string "/opt/homebrew/bin/zed"
defaults write net.sourceforge.skim-app.skim SKTeXEditorArguments -string '"%file":%line'

### RESTART AFFECTED SERVICES ###
for _app in Finder Dock SystemUIServer ControlCenter; do
  killall "$_app" >/dev/null 2>&1 || true
done
unset _app
