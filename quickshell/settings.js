.pragma library
// Everything the settings of the shell know (Settings.qml): parts of the bar, sections of
// the menus and names of the shortcuts, with their defaults.

// `island`: neighbours with the same one share a rounded island. `popup`: opens with a click, so it
// can also be under More (there as `more`). `text`: switch for the words next to the icon.
const modules = [
    { id: "assistant", name: "Assistant", icon: "chat_bubble", island: "assistant" },
    { id: "desktops", name: "Desktops", icon: "filter_none", island: "desktops" },
    { id: "window", name: "Window", icon: "web_asset", island: "window", text: "Show the title" },
    { id: "clock", name: "Clock", icon: "schedule", island: "clock", popup: "calendar", more: { name: "Calendar", icon: "calendar_month" }, text: "Show the date" },
    { id: "media", name: "Media", icon: "music_note", island: "media", popup: "media", text: "Show the title" },
    { id: "tray", name: "App icons", icon: "layers", island: "tray" },
    { id: "workspaces", name: "Saved workspaces", icon: "view_carousel", island: "tools", popup: "workspaces" },
    { id: "clipboard", name: "Clipboard", icon: "content_paste", island: "tools", popup: "clipboard" },
    { id: "wallpaper", name: "Wallpaper", icon: "wallpaper", island: "tools", popup: "wallpaper" },
    { id: "displays", name: "Displays", icon: "monitor", island: "tools", popup: "displays" },
    { id: "audio", name: "Sound", icon: "volume_up", island: "status", popup: "audio", text: "Show the volume" },
    { id: "bluetooth", name: "Bluetooth", icon: "bluetooth", island: "status", popup: "bluetooth", text: "Show the device name" },
    { id: "wifi", name: "Network", icon: "wifi", island: "status", popup: "wifi", text: "Show the network name" },
    { id: "power", name: "System", icon: "battery_full", island: "status", popup: "power", text: "Show the battery level" },
    { id: "settings", name: "Settings", icon: "settings", island: "tools" },
    { id: "more", name: "More", icon: "apps", island: "status" },
];

// Menus made of sections. They can be sorted and left out; `buttons` are single ones inside a section.
const menus = [
    { id: "power", name: "System", icon: "battery_full", sections: [
        { id: "battery", name: "Battery and power mode" },
        { id: "brightness", name: "Brightness" },
        { id: "session", name: "Session buttons", buttons: [
            { id: "lock", name: "Lock", icon: "lock" },
            { id: "logout", name: "Log out", icon: "logout" },
            { id: "sleep", name: "Sleep", icon: "bedtime" },
            { id: "reboot", name: "Reboot", icon: "restart_alt" },
            { id: "poweroff", name: "Power off", icon: "power_settings_new" },
        ] },
        { id: "phone", name: "Phone", buttons: [
            { id: "phone_file", name: "Send file", icon: "upload_file" },
            { id: "phone_clipboard", name: "Clipboard", icon: "content_paste_go" },
            { id: "phone_screen", name: "Screen", icon: "mobile_screen_share" },
            { id: "phone_ring", name: "Ring", icon: "notifications_active" },
        ] },
        { id: "background", name: "Background apps" },
    ] },
    { id: "calendar", name: "Calendar", icon: "calendar_month", sections: [
        { id: "month", name: "Month" },
        { id: "events", name: "Events of the day" },
        { id: "notifications", name: "Notifications" },
    ] },
    { id: "audio", name: "Sound", icon: "volume_up", sections: [
        { id: "speakers", name: "Speakers" },
        { id: "microphone", name: "Microphone" },
    ] },
];
const defaultHidden = ["power.sleep"];

// Names for hyprland/keys.lua. `digits`: held together with a number.
const shortcuts = [
    { group: "Shell", items: [
        { id: "settings", name: "Settings" },
        { id: "launcher", name: "App launcher" },
        { id: "emoji", name: "Emoji" },
        { id: "assistant", name: "Assistant" },
        { id: "calendar", name: "Calendar and notifications" },
        { id: "media", name: "Media" },
        { id: "workspaces", name: "Saved workspaces" },
        { id: "save_workspaces", name: "Save a workspace" },
        { id: "wallpaper", name: "Wallpaper" },
        { id: "random_wallpaper", name: "Random wallpaper" },
        { id: "displays", name: "Displays" },
        { id: "mirror", name: "Mirror or extend the screens" },
        { id: "close", name: "Close menus" },
        { id: "lock", name: "Lock the screen" },
        { id: "session", name: "Log out or power off" },
        { id: "brightness_up", name: "Brighter" },
        { id: "brightness_down", name: "Darker" },
    ] },
    { group: "Windows and desktops", items: [
        { id: "close_window", name: "Close the window" },
        { id: "fullscreen", name: "Fullscreen" },
        { id: "float", name: "Float or tile the window" },
        { id: "desktop", name: "Go to a desktop", digits: true },
        { id: "move_to_desktop", name: "Move the window to a desktop", digits: true },
        { id: "next_desktop", name: "Next desktop" },
        { id: "previous_desktop", name: "Previous desktop" },
    ] },
];

const lockTimes = [3, 5, 10, 15, 30, 0];
const zones = ["left", "center", "right"];
// Not parts of the bar, but they can be switched off as well
const services = ["notifications"];
const defaultBar = {
    left: ["assistant", "desktops", "window"],
    center: ["clock", "media"],
    right: ["tray", "audio", "bluetooth", "wifi", "power", "more"],
};
const defaultHideText = ["bluetooth", "wifi"];
const languages = [{ id: "en", name: "English" }, { id: "de", name: "Deutsch" }];

// Language of the session, "en" if the shell does not speak it. `env` reads a variable. Like gettext:
// LC_ALL before LC_MESSAGES before LANG, and LANGUAGE is a list of wishes that C and POSIX ignore.
function systemLanguage(env) {
    const known = raw => languages.find(l => l.id === raw.trim().split(/[-_.@]/)[0].toLowerCase())?.id ?? "";
    const raw = ["LC_ALL", "LC_MESSAGES", "LANG"].map(env).find(v => v) ?? "";
    const wishes = raw === "" || /^(C|POSIX)\b/.test(raw) ? [] : env("LANGUAGE").split(":");
    return wishes.concat([raw]).map(known).find(id => id !== "") ?? "en";
}

// Array.flatMap, which Qt does not have
function joined(items, lists) {
    return items.reduce((all, item) => all.concat(lists(item)), []);
}

function find(id) {
    return modules.find(m => m.id === id) ?? null;
}

// Settings from the file as the shell can rely on them: nothing twice, nothing unknown.
function normalised(raw) {
    const given = raw && typeof raw === "object" ? raw : {};
    const list = (value, known, fallback) => Array.isArray(value) ? known.filter(m => value.includes(m.id)).map(m => m.id) : fallback;
    const from = given.bar && typeof given.bar === "object" ? given.bar : defaultBar;
    const off = list(given.off, modules.concat(services.map(id => ({ id: id }))), []);
    const seen = off.slice();
    const bar = {};
    for (const zone of zones) {
        bar[zone] = [];
        for (const id of Array.isArray(from[zone]) ? from[zone] : []) {
            if (!find(id) || seen.includes(id)) continue;
            seen.push(id);
            bar[zone].push(id);
        }
    }
    const out = {
        bar: bar,
        position: given.position === "bottom" ? "bottom" : "top",
        language: languages.some(l => l.id === given.language) ? given.language : "auto",
        hideText: list(given.hideText, modules.filter(m => m.text), defaultHideText),
        off: off,
        menus: {},
        hidden: list(given.hidden, hideable(), defaultHidden),
        voiceOnline: given.voiceOnline === true,
        // Minutes without mains power until the screen locks, 0 is never. hypr/scripts/auto-lock.sh reads it.
        autoLock: lockTimes.includes(given.autoLock) ? given.autoLock : 10,
    };
    for (const menu of menus) out.menus[menu.id] = order(menu, given.menus);
    if (["off", "dock", "always"].includes(given.charge)) out.charge = given.charge;
    // These are read by hyprland/init.lua. Without them the options in hyprland.lua count.
    const keys = {};
    if (isObject(given.keys)) {
        for (const { id } of actions()) {
            if (Array.isArray(given.keys[id])) keys[id] = given.keys[id].filter(isText);
        }
    }
    if (Object.keys(keys).length > 0) out.keys = keys;
    if (Array.isArray(given.apps)) {
        out.apps = given.apps.filter(a => isObject(a) && isText(a.command)).map(a => ({
            name: isText(a.name) ? a.name : a.command,
            command: a.command,
            keys: (Array.isArray(a.keys) ? a.keys : []).filter(isText),
        }));
    }
    if (isObject(given.desktops)) {
        out.desktops = {};
        if (typeof given.desktops.shared === "boolean") out.desktops.shared = given.desktops.shared;
        if (Number.isInteger(given.desktops.count)) out.desktops.count = Math.max(1, Math.min(10, given.desktops.count));
    }
    if (isObject(given.lid)) {
        out.lid = {};
        for (const key of ["screen_off", "lock"]) {
            if (typeof given.lid[key] === "boolean") out.lid[key] = given.lid[key];
        }
    }
    return out;
}

function isObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}
function isText(value) {
    return typeof value === "string" && value.trim() !== "";
}

// Everything that can be hidden in a menu, as "menu.section" and "menu.button".
function hideable() {
    return joined(menus, menu => joined(menu.sections, s => [s].concat(s.buttons ?? [])).map(part => ({ id: menu.id + "." + part.id })));
}

// Sections of a menu in the chosen order. New ones keep their usual place at the end.
function order(menu, chosen) {
    const ids = menu.sections.map(s => s.id);
    const first = isObject(chosen) && Array.isArray(chosen[menu.id]) ? chosen[menu.id].filter((id, i, all) => ids.includes(id) && all.indexOf(id) === i) : [];
    return first.concat(ids.filter(id => !first.includes(id)));
}

// ---- shortcuts --------------------------------------------------------------------------------------
function actions() {
    return joined(shortcuts, g => g.items);
}

const keyNames = {
    SUPER: "Super", SHIFT: "Shift", CTRL: "Ctrl", ALT: "Alt", RETURN: "Enter", ESCAPE: "Esc", SPACE: "Space", TAB: "Tab", PRINT: "Print",
    BACKSPACE: "Backspace", DELETE: "Del", LEFT: "←", RIGHT: "→", UP: "↑", DOWN: "↓", PRIOR: "Page up", NEXT: "Page down",
    MOUSE_DOWN: "Wheel down", MOUSE_UP: "Wheel up", COMMA: ",", PERIOD: ".", MINUS: "-", PLUS: "+", NUMBERSIGN: "#",
    UDIAERESIS: "Ü", ODIAERESIS: "Ö", ADIAERESIS: "Ä", SSHARP: "ß", LESS: "<",
    XF86DISPLAY: "Display key", XF86MONBRIGHTNESSUP: "Brightness up", XF86MONBRIGHTNESSDOWN: "Brightness down",
};

// "SUPER + SHIFT + udiaeresis" as people say it: "Super + Shift + Ü". `tr` translates the names.
function keyLabel(keys, digits, tr) {
    const parts = keys.split("+").map(p => p.trim()).filter(p => p !== "")
        .map(p => keyNames[p.toUpperCase()] ? tr(keyNames[p.toUpperCase()]) : /^code:/i.test(p) ? tr("Key {n}", { n: p.slice(5) }) : p.replace(/^XF86/, ""));
    return parts.concat(digits ? ["1 … 9"] : []).join(" + ");
}

// The same shortcut always reads the same: modifiers in one order, upper case.
function sameKeys(a, b) {
    const plain = keys => keys.toUpperCase().split("+").map(p => p.trim()).sort().join("+");
    return plain(a) === plain(b);
}

// Hyprland's name for a pressed key, "" for a modifier or one that cannot be used. `scan` is the
// number of the key itself: Shift + 1 is another character on every keyboard layout.
const qtKeys = {
    0x01000000: "ESCAPE", 0x01000001: "TAB", 0x01000002: "TAB", 0x01000003: "BACKSPACE", 0x01000004: "RETURN", 0x01000005: "KP_Enter",
    0x01000006: "INSERT", 0x01000007: "DELETE", 0x01000009: "PRINT", 0x01000010: "HOME", 0x01000011: "END",
    0x01000012: "LEFT", 0x01000013: "UP", 0x01000014: "RIGHT", 0x01000015: "DOWN", 0x01000016: "PRIOR", 0x01000017: "NEXT",
    0x20: "SPACE", 0xc4: "adiaeresis", 0xd6: "odiaeresis", 0xdc: "udiaeresis", 0xdf: "ssharp",
};
const modifierKeys = [0x01000020, 0x01000021, 0x01000022, 0x01000023, 0x01001103, 0x01000053, 0x01000054, 0x01000024];

// Keys of laptops and keyboards that Hyprland knows by name
const scanKeys = {
    121: "XF86AudioMute", 122: "XF86AudioLowerVolume", 123: "XF86AudioRaiseVolume", 171: "XF86AudioNext", 172: "XF86AudioPlay",
    173: "XF86AudioPrev", 232: "XF86MonBrightnessDown", 233: "XF86MonBrightnessUp", 235: "XF86Display",
};

function pressedKey(key, scan) {
    if (modifierKeys.includes(key)) return "";
    if (scanKeys[scan]) return scanKeys[scan];
    if (scan >= 10 && scan <= 19) return String((scan - 9) % 10);
    if (key >= 0x41 && key <= 0x5a) return String.fromCharCode(key);
    if (key >= 0x01000030 && key <= 0x01000047) return "F" + (key - 0x01000030 + 1);
    return qtKeys[key] ?? (scan > 8 ? "code:" + scan : "");
}

// Alone, a key that writes or moves the cursor would be gone for every program.
function needsModifier(key) {
    return !/^(F\d+|XF86\w+|PRINT|code:\d+)$/.test(key) || /^code:([1-5]?\d|6[0-6]|94)$/.test(key);
}

// A shortcut as `hyprctl binds -j` lists it
function bindKeys(bind) {
    const mods = [[64, "SUPER"], [4, "CTRL"], [8, "ALT"], [1, "SHIFT"]].filter(m => bind.modmask & m[0]).map(m => m[1]);
    return mods.concat([bind.key !== "" ? bind.key : "code:" + bind.keycode]).join(" + ");
}

// Exec line of a .desktop file without the placeholders for files
function appCommand(exec, inTerminal) {
    const command = exec.replace(/%%|%[a-zA-Z]/g, m => m === "%%" ? "%" : "").replace(/\s+/g, " ").trim();
    return inTerminal ? "${TERMINAL:-xterm} -e " + command : command;
}

// Parts of a zone in groups, one for each island.
function islands(ids) {
    const out = [];
    for (const id of ids) {
        const last = out[out.length - 1];
        if (last && find(last[0]).island === find(id).island) last.push(id);
        else out.push([id]);
    }
    return out;
}

function inBar(bar) {
    return joined(zones, z => bar[z]);
}

// Only what opens something has a place under More.
function fitsMore(id) {
    return !!find(id).popup || ["assistant", "tray", "settings"].includes(id);
}

// Where a part is: a zone of the bar, "more" or "off".
function zoneOf(bar, off, id) {
    return zones.find(z => bar[z].includes(id)) ?? (off.includes(id) || !fitsMore(id) ? "off" : "more");
}

// { bar, off } with a part moved in front of another one, or to the end of the zone.
function moved(bar, off, id, zone, before) {
    const next = {};
    for (const z of zones) next[z] = bar[z].filter(other => other !== id);
    if (zones.includes(zone)) {
        const at = next[zone].indexOf(before);
        next[zone].splice(at < 0 ? next[zone].length : at, 0, id);
    }
    return { bar: next, off: off.filter(other => other !== id).concat(zone === "off" && fitsMore(id) ? [id] : []) };
}

// ---- the editor: one lane for each zone, for More and for what is off -------------------------------
const lane = { head: 34, pad: 10, chip: 34, gap: 6, space: 6 };

function laneIds(bar, off) {
    const rest = zone => modules.map(m => m.id).filter(id => zoneOf(bar, off, id) === zone);
    return zones.map(z => ({ zone: z, ids: bar[z] })).concat(["more", "off"].map(z => ({ zone: z, ids: rest(z) })));
}

// Places of lanes and chips. `widths`: width of each chip, `width`: of the editor.
function plan(bar, off, widths, width) {
    const lanes = [], chips = {};
    let y = 0;
    for (const { zone, ids } of laneIds(bar, off)) {
        let x = lane.pad, row = y + lane.head;
        for (const id of ids) {
            const w = widths[id] || 100;
            if (x > lane.pad && x + w > width - lane.pad) {
                x = lane.pad;
                row += lane.chip + lane.gap;
            }
            chips[id] = { x: x, y: row, w: w };
            x += w + lane.gap;
        }
        const height = row + lane.chip + lane.pad - y;
        lanes.push({ zone: zone, y: y, height: height });
        y += height + lane.space;
    }
    return { lanes: lanes, chips: chips, height: y - lane.space };
}

// Where a chip lands that is dragged to `left`, with its middle at height y. It takes the place whose
// start is closest to its own, so its width does not matter. Once it touches the right edge it cannot
// go any further, and the mouse decides. Measured without the chip itself, so the answer does not
// depend on where it was before.
function target(bar, off, widths, width, id, left, y, mouse) {
    const atEdge = left + widths[id] > width - lane.pad;
    const rest = moved(bar, off, id, "off", "").bar;
    const p = plan(rest, off, widths, width);
    const over = p.lanes.find(l => y < l.y + l.height + lane.space / 2) ?? p.lanes[p.lanes.length - 1];
    if (!zones.includes(over.zone)) return { zone: over.zone === "more" && fitsMore(id) ? "more" : "off", before: "" };
    const next = laneIds(rest, off).find(l => l.zone === over.zone).ids.find(other => {
        const c = p.chips[other];
        if (y >= c.y + lane.chip + lane.gap / 2) return false;
        return y < c.y - lane.gap / 2 || (atEdge ? mouse < c.x + c.w / 2 : left < c.x + (c.w + lane.gap) / 2);
    });
    return { zone: over.zone, before: next ?? "" };
}
