#!/usr/bin/env bash
# Laptop backlight control without root (systemd-logind SetBrightness).
#   brightness.sh get            -> prints current brightness in percent
#   brightness.sh set <pct>      -> sets brightness (1..100)
#   brightness.sh up|down [step] -> changes brightness by step percent (default 5)
set -euo pipefail

base=""
for d in /sys/class/backlight/*; do
    [[ -r "$d/max_brightness" ]] && { base="$d"; break; }
done
[[ -n "$base" ]] || { echo "no backlight device" >&2; exit 1; }

max=$(<"$base/max_brightness")
cur=$(<"$base/brightness")
pct=$(( (cur * 100 + max / 2) / max ))

case "${1:-get}" in
    get)  echo "$pct"; exit 0 ;;
    set)  target=${2:?percent required} ;;
    up)   target=$(( pct + ${2:-5} )) ;;
    down) target=$(( pct - ${2:-5} )) ;;
    *)    echo "usage: $0 get|set <pct>|up [step]|down [step]" >&2; exit 2 ;;
esac

target=${target%%.*}
(( target < 1 )) && target=1
(( target > 100 )) && target=100

busctl call org.freedesktop.login1 /org/freedesktop/login1/session/auto \
    org.freedesktop.login1.Session SetBrightness ssu backlight "${base##*/}" $(( target * max / 100 ))
echo "$target"
