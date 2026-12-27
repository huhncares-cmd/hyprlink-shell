<h1 align="center">hyprlink-shell</h1>

<p align="center">
  Quickshell Bar &amp; HyprLink Integration · Arch Linux · Hyprland · Native Notifications · Workspace Snapshots · AI Sidebar
</p>

<p align="center">
  <img src="assets/screenshots/desktop-system.png" alt="Hyprland desktop with Quickshell bar and System Popup" width="100%">
</p>

Modular Quickshell top bar, native Freedesktop notification daemon, workspace snapshot manager, docked AI Assistant sidebar, and seamless [`hyprlink-desktop`](https://github.com/huhncares-cmd/hyprlink-desktop) + [`HyprLink`](https://github.com/huhncares-cmd/hyprlink) Android integration — without forcing a full dotfiles takeover.

> [!IMPORTANT]
> **Dependency notice:** This bar depends on [`hyprlink-desktop`](https://github.com/huhncares-cmd/hyprlink-desktop) (install on Arch Linux via `makepkg -si`) for phone controls, inline notification replies, shared clipboard, and wallpaper palette sync. Enable `hyprlink.service` before starting Quickshell.

## Preview

<table>
  <tr>
    <td width="50%">
      <img src="assets/screenshots/desktop-ai-sidebar.png" alt="Quickshell AI Assistant sidebar and Calendar popup">
      <p align="center"><sub>Docked AI Assistant sidebar (screen context, shell tools, voice input) &amp; Calendar + Notifications</sub></p>
    </td>
    <td width="50%">
      <img src="assets/screenshots/desktop-notifications.png" alt="Native Quickshell notification overlay with inline reply and quick actions">
      <p align="center"><sub>Native Quickshell notification overlay with inline reply, clickable actions &amp; hover pause</sub></p>
    </td>
  </tr>
  <tr>
    <td colspan="2">
      <img src="assets/screenshots/desktop-workspaces.png" alt="Hyprland Workspace Snapshots popup" width="100%">
      <p align="center"><sub>Workspace snapshots preserving terminal working directories, active CLI apps &amp; Nautilus paths</sub></p>
    </td>
  </tr>
</table>

## Look

Everything takes its colours from the wallpaper: one seed colour, from which bar, popups, AI window, notifications, the HyprLink desktop app and the phone compute the same Material palette. A switch in the wallpaper popup turns that off and uses the fixed default colour. Nothing is loaded from the network: the fonts live in [`quickshell/fonts`](quickshell/fonts), and `stow_all.sh` makes them known to fontconfig. All pictures here show invented data.

## What's included

| Module | Features |
|---|---|
| **`quickshell/`** | Per-monitor top bar, center Calendar + embedded Notifications, interactive Media Player popup, Audio, Bluetooth, Wi-Fi, Clipboard history, Wallpaper + dynamic palette sync, Workspace Snapshots, Background/Tray App manager, and docked AI Sidebar |
| **`hyprlink/`** | Drop-in [`hyprlink/config.json`](hyprlink/config.json) connecting `hyprlink-desktop` to Quickshell (disables duplicate tray icon, enables wallpaper palette sync, calendar sync, inline notification replies, and shared AI sessions) |

### Assistant

The assistant is off until you switch it on: in the HyprLink desktop app under **Settings → What the phone may do → Assistant**, or with `hyprlink ai on`. While it is off, the chat icon is not in the bar and the sidebar does not open.

## Installation

```bash
git clone https://github.com/huhncares-cmd/hyprlink-shell.git ~/hyprlink-shell
cd ~/hyprlink-shell
./stow_all.sh quickshell hyprlink
```

New versions are published as [releases](https://github.com/huhncares-cmd/hyprlink-shell/releases). `hyprlink-desktop` tells you about them if **Settings → Check for updates automatically** is on. To update, run `git pull` in the folder and `./stow_all.sh quickshell hyprlink` again.

Then start Quickshell from your Hyprland config (`exec-once = quickshell` or `hl.exec_cmd("quickshell")`).

## Optional Hyprland keybinds & window rules

Every Quickshell popup and feature is controlled via `qs ipc call shell <action>` — simply paste the snippet matching your Hyprland config style into your own Hyprland config:

### Classic `hyprland.conf`

```ini
exec-once = quickshell

bind = SUPER, Return, exec, qs ipc call shell toggleAiSidebar
bind = SUPER, R, exec, qs ipc call shell toggleWallpaper
bind = SUPER ALT, S, exec, qs ipc call shell openSaveWorkspace
bind = SUPER ALT, W, exec, qs ipc call shell toggleWorkspaces
bind = SUPER, C, exec, qs ipc call shell toggleCalendar
bind = SUPER, M, exec, qs ipc call shell toggleMedia
bind = SUPER, Escape, exec, qs ipc call shell closePopups

bindel = , XF86MonBrightnessUp, exec, ~/.config/quickshell/brightness.sh up 5
bindel = , XF86MonBrightnessDown, exec, ~/.config/quickshell/brightness.sh down 5

windowrulev2 = float, title:^(HyprLink)$
windowrulev2 = center, title:^(HyprLink)$
windowrulev2 = size 900 620, title:^(HyprLink)$
```

### Hyprland 0.55+ Lua (`hyprland.lua`)

```lua
hl.exec_cmd("quickshell")

hl.bind("SUPER + RETURN",   hl.dsp.exec_cmd("qs ipc call shell toggleAiSidebar"))
hl.bind("SUPER + R",        hl.dsp.exec_cmd("qs ipc call shell toggleWallpaper"))
hl.bind("SUPER + ALT + S",  hl.dsp.exec_cmd("qs ipc call shell openSaveWorkspace"))
hl.bind("SUPER + ALT + W",  hl.dsp.exec_cmd("qs ipc call shell toggleWorkspaces"))
hl.bind("SUPER + C",        hl.dsp.exec_cmd("qs ipc call shell toggleCalendar"))
hl.bind("SUPER + M",        hl.dsp.exec_cmd("qs ipc call shell toggleMedia"))
hl.bind("SUPER + ESCAPE",   hl.dsp.exec_cmd("qs ipc call shell closePopups"))

hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("~/.config/quickshell/brightness.sh up 5"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("~/.config/quickshell/brightness.sh down 5"), { locked = true, repeating = true })

hl.window_rule({
    name   = "HyprLink Desktop Companion",
    match  = { title = "^HyprLink$" },
    float  = true,
    center = true,
    size   = { 900, 620 },
})
```

## License

[GNU General Public License v3.0 or later (GPL-3.0-or-later)](LICENSE)

Bundled fonts: Google Sans Flex ([SIL Open Font License 1.1](quickshell/fonts/GoogleSansFlex-OFL.txt)) and HyprLink Icons, a selection of Material Icons ([CC BY 4.0](quickshell/fonts/HyprLinkIcons-LICENSE.txt)).
