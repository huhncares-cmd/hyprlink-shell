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
    <td width="50%">
      <img src="assets/screenshots/desktop-workspaces.png" alt="Hyprland Workspace Snapshots popup">
      <p align="center"><sub>Workspace snapshots preserving terminal working directories, active CLI apps &amp; Nautilus paths</sub></p>
    </td>
    <td width="50%">
      <img src="assets/screenshots/desktop-displays.png" alt="Displays popup with a monitor on the left and the laptop on the right">
      <p align="center"><sub>Displays: drag the screens to where they stand on the desk, or mirror them</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="assets/screenshots/desktop-settings.png" alt="Settings window with the parts of the bar on the left, in the center and on the right">
      <p align="center"><sub>Settings: drag the parts of the bar to where you want them, or take them out</sub></p>
    </td>
    <td width="50%">
      <img src="assets/screenshots/desktop-menus.png" alt="Settings window with the system menu and switches next to its sections">
      <p align="center"><sub>Menus are changed right where you look at them: drag sections, hide what you do not need</sub></p>
    </td>
  </tr>
</table>

## Look

Everything takes its colours from the wallpaper: one seed colour, from which bar, popups, AI window, notifications, the HyprLink desktop app and the phone compute the same Material palette. A switch in the wallpaper popup turns that off and uses the fixed default colour. Nothing is loaded from the network: the fonts live in [`quickshell/fonts`](quickshell/fonts), and `stow_all.sh` makes them known to fontconfig. All pictures here show invented data.

## What's included

| Module | Features |
|---|---|
| **`quickshell/`** | Bar on every screen with parts you can move, Settings window (`Super + I`), center Calendar + embedded Notifications, interactive Media Player popup, Audio, Bluetooth, Wi-Fi, Clipboard history, Wallpaper + dynamic palette sync, Workspace Snapshots, Background/Tray App manager, and docked AI Sidebar |
| **`hyprlink/`** | Drop-in [`hyprlink/config.json`](hyprlink/config.json) connecting `hyprlink-desktop` to Quickshell (disables duplicate tray icon, enables wallpaper palette sync, calendar sync, inline notification replies, and shared AI sessions) |

### Assistant

The assistant is off until you switch it on: in the HyprLink desktop app under **Settings → What the phone may do → Assistant**, or with `hyprlink ai on`. While it is off, the chat icon is not in the bar and the sidebar does not open.

## Installation

```bash
git clone https://github.com/huhncares-cmd/hyprlink-shell.git ~/hyprlink-shell
cd ~/hyprlink-shell
./stow_all.sh quickshell hyprlink
```

New versions are published as [releases](https://github.com/huhncares-cmd/hyprlink-shell/releases). `hyprlink-desktop` tells you about them if **Settings → Check for updates automatically** is on. To update, run `git pull` in the folder and then `./stow_all.sh quickshell hyprlink` again, so that new files are linked too.

Then add one line to your `hyprland.lua`, below your own `hl.monitor` rules, and log in again:

```lua
require("~/.config/quickshell/hyprland").setup()
```

It starts the shell, sets its shortcuts, blurs the bar and the popups and takes care of screens and desktops. Everything else is done in the settings, and what comes with later versions works without another change. The shell needs Hyprland 0.55 or newer with the Lua config.

> [!NOTE]
> Up to version 3.0.0 this page had a longer snippet to paste. Remove it when you add the line, otherwise the shell starts twice.

## Settings

`Super + I` opens the settings. You also find them as **Shell Settings** in your app launcher, under **More** in the bar, or with a right click on an empty place in the bar. They are a normal window that you can move, resize and close like any other; `Super + I` brings it to the desktop you are on.

| Page | What you can change |
|---|---|
| **Bar** | Drag the parts of the bar to the left, center or right, under **More**, or to **Off**. Show or hide their text, place the bar at the top or bottom |
| **Menus** | The system, calendar and sound menus as they really look: drag their sections, hide sections or single buttons |
| **Shortcuts** | Shortcuts for the shell, windows and desktops, and for starting apps. Click one and press the new keys |
| **Screens** | Arrange the screens, choose the primary one, own desktops for each screen or shared ones and how many, and what happens when the laptop is closed |
| **Features** | What runs in the background: phone connection and assistant (both also in HyprLink) and notifications. Off means it really stops |

Your choices are saved in `~/.config/hyprlink-shell/settings.json`, the arrangement of the screens in `~/.local/state/hyprlink-shell/`. Updates leave both alone. If you keep your own dotfiles, `settings.json` can be a link to a file in them.

### Shortcuts

| Name | Shortcut | Action |
|---|---|---|
| `settings` | `Super + I` | Settings |
| `assistant` | `Super + Enter` | Assistant (while it is on) |
| `wallpaper` | `Super + R` | Wallpaper and colours |
| `save_workspaces` | `Super + Alt + S` | Save the open windows of a workspace |
| `workspaces` | `Super + Alt + W` | Saved workspaces |
| `calendar` | `Super + C` | Calendar and notifications |
| `media` | `Super + M` | Media player |
| `displays` | `Super + Shift + D` | Arrange the screens |
| `mirror` | `Super + Shift + P`, `XF86Display` | Mirror the screens, or show them side by side again |
| `close` | `Super + Escape` | Close popups |
| `brightness_up`, `brightness_down` | brightness keys | Brightness of the display |

These have no shortcut until you give them one, because most Hyprland configs already have their own: `close_window`, `fullscreen`, `float`, `lock`, `next_desktop`, `previous_desktop`, `desktop` and `move_to_desktop`. The last two are keys you hold together with a number, for example `Super` for desktop 1 to 10. `close_window` closes an open menu first, so it never hits the program behind it.

### Options in `hyprland.lua`

If you prefer a file, or want the same start on several computers, pass options to `setup()`. All of them are optional. What you change in the settings comes first.

```lua
require("~/.config/quickshell/hyprland").setup({
    mod = "SUPER",                          -- replaces MOD in the shortcuts
    keys = {
        calendar = "MOD + F1",              -- another shortcut
        workspaces = { "MOD + F2", "F9" },  -- several
        media = false,                      -- none
        desktop = "MOD",                    -- MOD + 1 … 9 and 0
    },
    apps = {
        { name = "Terminal", keys = "MOD + T", command = "kitty" },
    },
    monitors = {                            -- like hl.monitor, by connector
        ["DP-1"] = { mode = "2560x1440@144", scale = 1 },
        [""] = { scale = 1.5 },             -- all other screens
    },
    primary = "DP-1",                       -- or a list, the first connected one counts
    desktops = { shared = false, primary = 5, others = 2 },  -- or { shared = true, count = 5 }
    lid = { screen_off = true, lock = true },  -- when the laptop is closed
    autostart = false,                      -- start `quickshell` yourself
})
```

## License

[GNU General Public License v3.0 or later (GPL-3.0-or-later)](LICENSE)

Bundled fonts: Google Sans Flex ([SIL Open Font License 1.1](quickshell/fonts/GoogleSansFlex-OFL.txt)) and HyprLink Icons, a selection of Material Icons ([CC BY 4.0](quickshell/fonts/HyprLinkIcons-LICENSE.txt)).
