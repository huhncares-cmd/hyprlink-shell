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

validate_num() {
    local v="$1"
    if [[ ! "$v" =~ ^[0-9]{1,3}(\.[0-9]+)?$ ]]; then
        echo "invalid numeric argument: $v" >&2
        exit 2
    fi
}

case "${1:-get}" in
    get)  echo "$pct"; exit 0 ;;
    set)
        val=${2:?percent required}
        validate_num "$val"
        target=$(( 10#${val%%.*} ))
        ;;
    up)
        step=${2:-5}
        validate_num "$step"
        target=$(( pct + 10#${step%%.*} ))
        ;;
    down)
        step=${2:-5}
        validate_num "$step"
        target=$(( pct - 10#${step%%.*} ))
        ;;
    *)    echo "usage: $0 get|set <pct>|up [step]|down [step]" >&2; exit 2 ;;
esac

(( target < 1 )) && target=1
(( target > 100 )) && target=100

raw=$(( target * max / 100 ))
(( raw < 1 )) && raw=1

busctl call org.freedesktop.login1 /org/freedesktop/login1/session/auto \
    org.freedesktop.login1.Session SetBrightness ssu backlight "${base##*/}" "$raw"
echo "$target"
