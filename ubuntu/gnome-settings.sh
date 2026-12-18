#!/bin/bash
# Standalone GNOME settings script for a fresh Ubuntu desktop.
# Applies macOS-style shortcut overrides (freeing Super shortcuts for Ghostty
# and Firefox) together with desktop, input method, privacy, power and app
# preferences collected from this machine. Safe to rerun (idempotent).

set -euo pipefail

if [[ "${XDG_CURRENT_DESKTOP:-}" != *GNOME* ]]; then
  echo 'Warning: XDG_CURRENT_DESKTOP does not look like GNOME; continuing anyway.' >&2
fi

set_if_changed() {
  local schema="$1" key="$2" value="$3" current
  if ! gsettings list-keys "$schema" 2>/dev/null | grep -qx "$key"; then
    echo "SKIP (unavailable): $schema $key"
    return 0
  fi
  current="$(gsettings get "$schema" "$key")"
  if [[ "$current" != "$value" ]]; then
    echo "SET  $schema $key = $value (was: $current)"
    gsettings set "$schema" "$key" "$value"
  fi
}

# --- Keyboard Shortcuts: Free Super for macOS-style app bindings ---
# Disable single Super tap opening Activities Overview.
set_if_changed org.gnome.mutter overlay-key "''"

# Free Super+Space for application view (Spotlight-like) and unbind input source
# switching on Super+Space.
set_if_changed org.gnome.desktop.wm.keybindings switch-input-source "@as []"
set_if_changed org.gnome.desktop.wm.keybindings switch-input-source-backward "@as []"
set_if_changed org.gnome.shell.keybindings toggle-application-view "['<Super>space']"

# Free Super+S (Save), Super+N (New window), Super+F (Find), Super+D (Ghostty split).
set_if_changed org.gnome.shell.keybindings toggle-quick-settings "@as []"
set_if_changed org.gnome.shell.keybindings focus-active-notification "@as []"
set_if_changed org.gnome.shell.keybindings toggle-message-tray "@as []"
set_if_changed org.gnome.desktop.wm.keybindings show-desktop "['<Primary><Alt>d']"

# Free Super+1..9 for tab switching and Super+0 for zoom reset.
for i in {1..9}; do
  set_if_changed org.gnome.shell.keybindings "switch-to-application-$i" "@as []"
done
# Disable Ubuntu Dock hotkeys (Super+1..9, Super+0, Super+Q overlay).
set_if_changed org.gnome.shell.extensions.dash-to-dock hot-keys false
set_if_changed org.gnome.shell.extensions.dash-to-dock shortcut "@as []"

# Free Super+P from monitor switching (keep hardware display key).
set_if_changed org.gnome.mutter.keybindings switch-monitor "['XF86Display']"

# Free Super+Page_Up / Page_Down for terminal scrolling.
set_if_changed org.gnome.desktop.wm.keybindings switch-to-workspace-left "['<Control><Alt>Left']"
set_if_changed org.gnome.desktop.wm.keybindings switch-to-workspace-right "['<Control><Alt>Right']"

# Free Super+Arrow keys from Mutter and Ubuntu Tiling Assistant (keep numpad).
set_if_changed org.gnome.mutter.keybindings toggle-tiled-left "@as []"
set_if_changed org.gnome.mutter.keybindings toggle-tiled-right "@as []"
set_if_changed org.gnome.shell.extensions.tiling-assistant tile-left-half "['<Super>KP_4']"
set_if_changed org.gnome.shell.extensions.tiling-assistant tile-right-half "['<Super>KP_6']"
set_if_changed org.gnome.shell.extensions.tiling-assistant tile-maximize "['<Super>KP_5']"
set_if_changed org.gnome.shell.extensions.tiling-assistant restore-window "@as []"

# Free Super+L for Firefox address bar (disable lock screen shortcut).
set_if_changed org.gnome.settings-daemon.plugins.media-keys screensaver "@as []"

# Free Super+H (editor replace), Super+O (open file), Super+Alt+S (save all),
# Super+` (VS Code window switch), and Super+Shift+Arrows (text selection).
set_if_changed org.gnome.desktop.wm.keybindings minimize "@as []"
set_if_changed org.gnome.settings-daemon.plugins.media-keys rotate-video-lock-static "['XF86RotationLockToggle']"
set_if_changed org.gnome.settings-daemon.plugins.media-keys screenreader "@as []"
set_if_changed org.gnome.desktop.wm.keybindings switch-group "['<Alt>Above_Tab']"
set_if_changed org.gnome.desktop.wm.keybindings switch-group-backward "['<Shift><Alt>Above_Tab']"
set_if_changed org.gnome.desktop.wm.keybindings move-to-monitor-left "@as []"
set_if_changed org.gnome.desktop.wm.keybindings move-to-monitor-right "@as []"
set_if_changed org.gnome.desktop.wm.keybindings move-to-monitor-up "@as []"
set_if_changed org.gnome.desktop.wm.keybindings move-to-monitor-down "@as []"

# --- Workspaces & Window Behavior ---
set_if_changed org.gnome.mutter dynamic-workspaces false
set_if_changed org.gnome.mutter edge-tiling false
set_if_changed org.gnome.desktop.wm.preferences num-workspaces 1

# --- Appearance & Display ---
set_if_changed org.gnome.desktop.interface color-scheme "'prefer-dark'"
set_if_changed org.gnome.desktop.interface gtk-theme "'Yaru-dark'"
set_if_changed org.gnome.desktop.interface icon-theme "'Yaru-dark'"
# 2x integer scaling for HiDPI displays (adjust or remove on 1x monitors).
set_if_changed org.gnome.desktop.interface scaling-factor "uint32 2"

# --- Dock & Desktop Icons ---
set_if_changed org.gnome.shell.extensions.dash-to-dock dock-position "'BOTTOM'"
set_if_changed org.gnome.shell.extensions.dash-to-dock extend-height false
set_if_changed org.gnome.shell.extensions.dash-to-dock show-mounts false
set_if_changed org.gnome.shell.extensions.dash-to-dock show-trash false
set_if_changed org.gnome.shell.extensions.ding show-home false
set_if_changed org.gnome.shell.extensions.ding start-corner "'top-left'"

# --- Input Method (IBus libpinyin) ---
set_if_changed org.gnome.desktop.input-sources sources "[('ibus', 'libpinyin')]"
set_if_changed org.gnome.desktop.input-sources per-window true
set_if_changed com.github.libpinyin.ibus-libpinyin.libpinyin init-chinese false
set_if_changed com.github.libpinyin.ibus-libpinyin.libpinyin english-input-mode true
set_if_changed com.github.libpinyin.ibus-libpinyin.libpinyin main-switch "'<Shift>'"
set_if_changed com.github.libpinyin.ibus-libpinyin.libpinyin punct-switch "''"
set_if_changed com.github.libpinyin.ibus-libpinyin.libpinyin trad-switch "''"
set_if_changed com.github.libpinyin.ibus-libpinyin.libpinyin lookup-table-page-size 8
set_if_changed com.github.libpinyin.ibus-libpinyin.libpinyin correct-pinyin false

# --- Peripherals, Power, Privacy & Notifications ---
set_if_changed org.gnome.desktop.peripherals.keyboard numlock-state true
set_if_changed org.gnome.settings-daemon.plugins.power sleep-inactive-ac-timeout 3600
set_if_changed org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type "'nothing'"
set_if_changed org.gnome.desktop.notifications show-in-lock-screen false
set_if_changed org.gnome.desktop.privacy old-files-age "uint32 14"
set_if_changed org.gnome.desktop.privacy recent-files-max-age 7
set_if_changed org.gnome.desktop.privacy remove-old-temp-files true
set_if_changed org.gnome.desktop.privacy remove-old-trash-files true
set_if_changed org.gnome.desktop.screen-time-limits history-enabled false
set_if_changed org.gnome.desktop.search-providers disable-external true

# --- Files (Nautilus) & File Chooser ---
set_if_changed org.gnome.nautilus.preferences default-folder-viewer "'list-view'"
set_if_changed org.gnome.nautilus.list-view default-visible-columns "['name', 'size', 'type', 'date_modified']"
set_if_changed org.gtk.gtk4.Settings.FileChooser show-hidden false
set_if_changed org.gtk.gtk4.Settings.FileChooser sort-directories-first true
set_if_changed org.gtk.Settings.FileChooser sort-directories-first true

# --- GNOME Text Editor ---
set_if_changed org.gnome.TextEditor style-variant "'dark'"
set_if_changed org.gnome.TextEditor style-scheme "'Adwaita-dark'"
set_if_changed org.gnome.TextEditor use-system-font false
set_if_changed org.gnome.TextEditor custom-font "'CaskaydiaCove Nerd Font Mono 11'"
set_if_changed org.gnome.TextEditor show-line-numbers true
set_if_changed org.gnome.TextEditor highlight-current-line true
set_if_changed org.gnome.TextEditor indent-style "'space'"
set_if_changed org.gnome.TextEditor tab-width "uint32 4"
set_if_changed org.gnome.TextEditor right-margin-position "uint32 79"
set_if_changed org.gnome.TextEditor spellcheck false
set_if_changed org.gnome.TextEditor restore-session false

# --- Ptyxis Terminal ---
set_if_changed org.gnome.Ptyxis audible-bell false
set_if_changed org.gnome.Ptyxis cursor-shape "'ibeam'"
set_if_changed org.gnome.Ptyxis enable-a11y false
set_if_changed org.gnome.Ptyxis use-system-font false
set_if_changed org.gnome.Ptyxis font-name "'MesloLGS Nerd Font Mono 11'"
set_if_changed org.gnome.Ptyxis restore-session false
set_if_changed org.gnome.Ptyxis text-blink-mode "'focused'"

# Match macOS Ghostty shortcuts in Ptyxis (Super = Cmd).
set_if_changed org.gnome.Ptyxis.Shortcuts copy-clipboard "'<Super>c'"
set_if_changed org.gnome.Ptyxis.Shortcuts paste-clipboard "'<Super>v'"
set_if_changed org.gnome.Ptyxis.Shortcuts select-all "'<Super>a'"
set_if_changed org.gnome.Ptyxis.Shortcuts new-tab "'<Super>t'"
set_if_changed org.gnome.Ptyxis.Shortcuts close-tab "'<Super>w'"
set_if_changed org.gnome.Ptyxis.Shortcuts new-window "'<Super>n'"
set_if_changed org.gnome.Ptyxis.Shortcuts close-window "'<Super>q'"
set_if_changed org.gnome.Ptyxis.Shortcuts search "'<Super>f'"
set_if_changed org.gnome.Ptyxis.Shortcuts preferences "'<Super>comma'"
set_if_changed org.gnome.Ptyxis.Shortcuts zoom-in "'<Super>plus'"
set_if_changed org.gnome.Ptyxis.Shortcuts zoom-out "'<Super>minus'"
set_if_changed org.gnome.Ptyxis.Shortcuts zoom-one "'<Super>0'"
set_if_changed org.gnome.Ptyxis.Shortcuts toggle-fullscreen "'<Super>Return'"
set_if_changed org.gnome.Ptyxis.Shortcuts reset-and-clear "'<Super>k'"
set_if_changed org.gnome.Ptyxis.Shortcuts undo-close-tab "'<Super>z'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-1 "'<Super>1'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-2 "'<Super>2'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-3 "'<Super>3'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-4 "'<Super>4'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-5 "'<Super>5'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-6 "'<Super>6'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-7 "'<Super>7'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-8 "'<Super>8'"
set_if_changed org.gnome.Ptyxis.Shortcuts focus-tab-last "'<Super>9'"

echo 'Done.'
