#!/usr/bin/env bash
# Fast helper for the hyprlock widgets, without subprocesses where possible.
#   caps    hint while Caps Lock is on
#   date    day and month in the language of the shell
#   cards   path of the picture with player and batteries. hyprlock waits for the answer, so a new
#           one is drawn in the background (hyprlock-info.py) and is found a second later.

RUNTIME="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
ART_DIR="$RUNTIME/hyprlock-art"
EMPTY_PNG="$ART_DIR/empty.png"
NEWEST="$ART_DIR/newest.png"      # link to the last picture, hyprlock starts with it
PALETTE="$HOME/.config/quickshell/palette.json"
NBSP=$'\xc2\xa0'

ICON_CAPS=$'\U0000f57e'   # font "HyprLink Icons", names: quickshell/ui/Icons.js

# Language of the shell (its settings, otherwise the system); every language but German reads English
german() {
    local settings="${XDG_CONFIG_HOME:-$HOME/.config}/hyprlink-shell/settings.json" chosen=""
    [[ -r "$settings" && "$(<"$settings")" =~ \"language\"[[:space:]]*:[[:space:]]*\"(en|de)\" ]] && chosen="${BASH_REMATCH[1]}"
    [[ "${chosen:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}" == de* ]]
}

icon() { printf "<span font_family='HyprLink Icons' size='125%%' rise='-2.5pt'>%s</span>" "$1"; }

# Sets PC and PC_CHARGING; both stay empty on a PC without battery
read_pc() {
    local bat st
    PC="" PC_CHARGING=""
    for bat in /sys/class/power_supply/BAT*; do
        [[ -r "$bat/capacity" ]] || continue
        read -r PC < "$bat/capacity"
        read -r st < "$bat/status"
        [[ "$st" == "Charging" ]] && PC_CHARGING=1
        return
    done
}

# Sets PHONE, PHONE_NAME and PHONE_CHARGING from the newest state of HyprLink, at most ten minutes old
read_phone() {
    local f raw now best_raw="" best_ts=0 ts
    PHONE="" PHONE_NAME="" PHONE_CHARGING=""
    printf -v now '%(%s)T' -1
    for f in "$RUNTIME/quickshell-ai/phone-state.json" "$RUNTIME/hyprlink/phone-state.json"; do
        [[ -r "$f" ]] || continue
        raw="$(<"$f")"
        if [[ "$raw" =~ \"last_seen\"[[:space:]]*:[[:space:]]*([0-9]+) ]]; then
            ts="${BASH_REMATCH[1]}"
            if (( ts > best_ts )); then
                best_ts="$ts"
                best_raw="$raw"
            fi
        fi
    done
    [[ -n "$best_raw" ]] && (( now - best_ts <= 600 )) || return
    [[ "$best_raw" =~ \"battery\"[[:space:]]*:[[:space:]]*([0-9]+) ]] && PHONE="${BASH_REMATCH[1]}"
    [[ "$best_raw" =~ \"name\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]] && PHONE_NAME="${BASH_REMATCH[1]:0:40}"
    [[ "$best_raw" =~ \"charging\"[[:space:]]*:[[:space:]]*true ]] && PHONE_CHARGING=1
}

cmd_date() {
    local weekday day month
    LC_ALL=C printf -v weekday '%(%u)T' -1
    LC_ALL=C printf -v day '%(%-d)T' -1
    LC_ALL=C printf -v month '%(%-m)T' -1
    if german; then
        local days=(Montag Dienstag Mittwoch Donnerstag Freitag Samstag Sonntag)
        local months=(Januar Februar März April Mai Juni Juli August September Oktober November Dezember)
        day="$day."
    else
        local days=(Monday Tuesday Wednesday Thursday Friday Saturday Sunday)
        local months=(January February March April May June July August September October November December)
    fi
    printf "<span font_desc='Google Sans Flex @wght=560,opsz=22'>%s, %s %s</span>\n" "${days[weekday - 1]}" "$day" "${months[month - 1]}"
}

cmd_caps() {
    local hint="Caps Lock is on"
    german && hint="Feststelltaste ist an"
    if grep -q 1 /sys/class/leds/*capslock/brightness 2>/dev/null; then
        printf "%s  <span font_desc='Google Sans Flex @wght=500'>%s</span>\n" "$(icon "$ICON_CAPS")" "$hint"
    else
        printf '%s\n' "$NBSP"
    fi
}

cmd_cards() {
    local sep=$'\x1f' status title artist url palette="" state key language=en
    german && language=de
    IFS="$sep" read -r status title artist url < <(
        playerctl metadata --format "{{status}}$sep{{xesam:title}}$sep{{xesam:artist}}$sep{{mpris:artUrl}}" 2>/dev/null)
    [[ "$status" == "Playing" || "$status" == "Paused" ]] && [[ -n "$title" ]] || status="" title="" artist="" url=""
    read_pc
    read_phone
    [[ -n "$title$PC$PHONE" ]] || { printf '%s\n' "$EMPTY_PNG"; return; }

    [[ -r "$PALETTE" ]] && [[ "$(<"$PALETTE")" =~ \"primary\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]] && palette="${BASH_REMATCH[1]}"
    printf -v state '%s\n' "$status" "$title" "$artist" "$url" "$PC" "$PC_CHARGING" "$PHONE_NAME" "$PHONE" "$PHONE_CHARGING" "$language" "$palette"
    # hyprlock-info.py names the picture after the hash of the same text
    key="$(printf '%s' "$state" | sha256sum)"
    if [[ -s "$ART_DIR/${key:0:16}.png" ]]; then
        ln -sfn "${key:0:16}.png" "$NEWEST"
    else
        printf '%s' "$state" | setsid -f "$(dirname "$0")/hyprlock-info.py" >/dev/null 2>&1
    fi
    # Until the new picture is there, keep the one that is on the screen
    if [[ -s "$NEWEST" ]]; then
        printf '%s\n' "$ART_DIR/$(readlink "$NEWEST")"
    else
        printf '%s\n' "$EMPTY_PNG"
    fi
}

case "${1:-}" in
    caps)   cmd_caps ;;
    date)   cmd_date ;;
    cards)  cmd_cards ;;
    *)      printf '%s\n' "$NBSP" ;;
esac
