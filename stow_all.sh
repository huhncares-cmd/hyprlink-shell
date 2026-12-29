#!/usr/bin/env bash
# Symlink all dotfile packages (or only the packages passed as arguments) into ~/.config/<pkg>.
# The package "home" goes straight into ~.
# Example:
#   ./stow_all.sh                    # stow every package
#   ./stow_all.sh quickshell hyprlink # stow only the Quickshell bar + HyprLink config
set -euo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DEST="${XDG_CONFIG_HOME:-$HOME/.config}"

if ! command -v stow &>/dev/null; then
    echo "Installing GNU Stow..."
    sudo pacman -S --noconfirm stow
fi

mkdir -p "$CONFIG_DEST"

# Remove stale symlinks left behind by older layouts (only those pointing inside this dotfiles repo)
for entry in "$CONFIG_DEST"/*; do
    if [[ -L "$entry" && ! -e "$entry" ]]; then
        target_link="$(readlink "$entry" || true)"
        if [[ "$target_link" == *"$DOTFILES_DIR"* || "$target_link" == *"dotfiles/"* ]]; then
            echo "Removing stale dotfiles symlink: $entry"
            rm -f "$entry"
        fi
    fi
done

# Clean up stale wireplumber links if previously folded
if [[ -d "$CONFIG_DEST/wireplumber" && ! -L "$CONFIG_DEST/wireplumber" ]]; then
    find "$CONFIG_DEST/wireplumber" -type l ! -exec test -e {} \; -delete
    rmdir --ignore-fail-on-non-empty "$CONFIG_DEST/wireplumber/wireplumber.conf.d" "$CONFIG_DEST/wireplumber" 2>/dev/null || true
fi

cd "$DOTFILES_DIR"

PACKAGES=()
if [[ $# -gt 0 ]]; then
    for arg in "$@"; do
        pkg="${arg%/}"
        if [[ -z "$pkg" || "$pkg" == *"/"* || "$pkg" == *".."* ]]; then
            echo "Error: invalid package name '$arg'" >&2
            exit 1
        fi
        if [[ ! -d "$DOTFILES_DIR/$pkg" ]]; then
            echo "Error: package directory '$pkg' not found in $DOTFILES_DIR" >&2
            exit 1
        fi
        PACKAGES+=("$pkg")
    done
else
    for dir in */; do
        pkg="${dir%/}"
        [[ "$pkg" == .* ]] && continue
        # Non-config directories (package lists, README assets, test suite, repo scripts and files for /etc)
        [[ "$pkg" == packages || "$pkg" == assets || "$pkg" == tests || "$pkg" == scripts || "$pkg" == system ]] && continue
        PACKAGES+=("$pkg")
    done
fi

for pkg in "${PACKAGES[@]}"; do
    target="$CONFIG_DEST/$pkg"
    [[ "$pkg" == home ]] && target="$HOME"
    ignore=(--ignore="__pycache__")
    # HyprLink replaces its config when it saves, so after the first start this is a file of its own
    if [[ "$pkg" == hyprlink && -f "$target/config.json" && ! -L "$target/config.json" ]]; then
        ignore+=(--ignore='^config\.json')
    fi
    mkdir -p "$target"
    echo "Stowing $pkg -> $target"
    stow --restow --no-folding "${ignore[@]}" --dir="$DOTFILES_DIR" --target="$target" "$pkg"
done

# hyprlock finds the shell's fonts through fontconfig, app launchers its settings
if [[ " ${PACKAGES[*]} " == *" quickshell "* ]]; then
    APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
    mkdir -p "$APPS"
    ln -sfn "$DOTFILES_DIR/quickshell/hyprlink-shell-settings.desktop" "$APPS/hyprlink-shell-settings.desktop"
    FONT_LINK="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/hyprlink-shell"
    if [[ -L "$FONT_LINK" || ! -e "$FONT_LINK" ]]; then
        mkdir -p "$(dirname "$FONT_LINK")"
        ln -sfn "$DOTFILES_DIR/quickshell/fonts" "$FONT_LINK"
        command -v fc-cache &>/dev/null && fc-cache "$(dirname "$FONT_LINK")" || true
    fi
fi

echo "Done: linked ${#PACKAGES[@]} package(s) into $CONFIG_DEST."
