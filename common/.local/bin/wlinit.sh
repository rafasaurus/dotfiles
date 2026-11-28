#!/bin/sh
# Startup script for wayland session

"$HOME/.local/bin/helpers/display" --autostart &
systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_RUNTIME_DIR QT_QPA_PLATFORMTHEME XCURSOR_THEME XCURSOR_SIZE &
dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_RUNTIME_DIR &
dbus-update-activation-environment --systemd --all &
syncthing --no-browser &
relaunch_statusbar.sh
set_wallpaper.sh
wmbubble &
bluetoothctl power on &
autored
xrdb -merge ~/.Xresources &
mako &
notify-send "Welcome to Rice of rafasaurus" &

# Restart portals to pick up new environment
systemctl --user stop xdg-desktop-portal xdg-desktop-portal-wlr pipewire pipewire-pulse wireplumber
systemctl --user start xdg-desktop-portal xdg-desktop-portal-wlr pipewire pipewire-pulse wireplumber
# killall pipewire pipewire-pulse wireplumber; pipewire & disown; pipewire-pulse & disown; wireplumber & disown;
