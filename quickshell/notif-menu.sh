#!/usr/bin/env bash
# Sleek Graphite Dark context menu for makoctl menu (reads action lines from stdin)
INPUT="$(cat)"
[ -z "$INPUT" ] && exit 0
LINES="$(printf '%s\n' "$INPUT" | wc -l)"
HEIGHT=$(( LINES * 38 + 16 ))
[ "$HEIGHT" -gt 320 ] && HEIGHT=320
printf '%s\n' "$INPUT" | exec wofi \
  --dmenu \
  --hide-search \
  --gtk-dark \
  --no-actions \
  --insensitive \
  --hide-scroll \
  --location=top_right \
  --xoffset=-12 \
  --yoffset=12 \
  --width=280 \
  --height="$HEIGHT" \
  --cache-file=/dev/null \
  --style="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/wofi-notif.css"
