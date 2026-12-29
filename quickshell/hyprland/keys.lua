-- Shortcuts of the shell, of windows and desktops, and those that start programs. The settings of
-- the shell change them while Hyprland runs.

local M = {}

local folder = debug.getinfo(1, "S").source:match("^@(.*/)")
local bound = {}
local mod = "SUPER"

-- Used unless hyprland.lua or the settings say otherwise. What Hyprland configs usually have
-- themselves (launcher, windows, desktops, lock) has no shortcut here, so that nothing happens twice.
M.defaults = {
    settings         = { "MOD + I" },
    assistant        = { "MOD + RETURN" },
    emoji            = { "MOD + PERIOD" },
    launcher         = {},
    session          = {},
    random_wallpaper = {},
    wallpaper        = { "MOD + R" },
    save_workspaces  = { "MOD + ALT + S" },
    workspaces       = { "MOD + ALT + W" },
    calendar         = { "MOD + C" },
    media            = { "MOD + M" },
    displays         = { "MOD + SHIFT + D" },
    mirror           = { "MOD + SHIFT + P", "XF86Display" },
    close            = { "MOD + ESCAPE" },
    brightness_up    = { "XF86MonBrightnessUp" },
    brightness_down  = { "XF86MonBrightnessDown" },
    close_window     = {},
    fullscreen       = {},
    float            = {},
    lock             = {},
    next_desktop     = {},
    previous_desktop = {},
    desktop          = {},      -- held together with 1 … 9 and 0
    move_to_desktop  = {},
}

local function call(action)
    return hl.dsp.exec_cmd("qs ipc call shell " .. action)
end

local function brightness(change)
    return hl.dsp.exec_cmd("'" .. folder:gsub("'", "'\\''") .. "../brightness.sh' " .. change)
end

-- An open menu has the keyboard, but is no window: closing would hit the program behind it.
local function close_window()
    local menus = hl.get_layers({ namespace = "quickshell-popup" })
    hl.dispatch(#menus > 0 and call("closePopup") or hl.dsp.window.close())
end

local function actions(displays, desktops)
    local held = { locked = true, repeating = true }
    return {
        settings         = { call("toggleSettings") },
        assistant        = { call("toggleAiSidebar") },
        emoji            = { call("toggleEmoji") },
        launcher         = { call("toggleLauncher") },
        session          = { call("toggleSession") },
        random_wallpaper = { call("randomWallpaper") },
        wallpaper        = { call("toggleWallpaper") },
        save_workspaces  = { call("openSaveWorkspace") },
        workspaces       = { call("toggleWorkspaces") },
        calendar         = { call("toggleCalendar") },
        media            = { call("toggleMedia") },
        displays         = { call("togglePopup displays") },
        mirror           = { function() displays.toggle_mirror() end },
        close            = { call("closePopups") },
        brightness_up    = { brightness("up 5"), held },
        brightness_down  = { brightness("down 5"), held },
        close_window     = { close_window },
        fullscreen       = { hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }) },
        float            = { hl.dsp.window.float({ action = "toggle" }) },
        lock             = { hl.dsp.exec_cmd("pidof hyprlock >/dev/null || hyprlock") },
        next_desktop     = { function() desktops.cycle(1) end },
        previous_desktop = { function() desktops.cycle(-1) end },
    }
end

-- "A", { "A", "B" } or false (none) as a list with the real name of MOD.
local function as_list(keys)
    if type(keys) == "string" then keys = { keys } end
    local out = {}
    for _, key in ipairs(type(keys) == "table" and keys or {}) do
        if type(key) == "string" and key ~= "" then table.insert(out, (key:gsub("%f[%w]MOD%f[%W]", mod))) end
    end
    return out
end

-- What is in use: { keys = { settings = { "SUPER + I" }, … }, apps = { { name, command, keys }, … } }.
-- `chosen` comes from the settings, `options` from hyprland.lua.
function M.resolve(chosen, options)
    mod = options.mod or "SUPER"
    local keys, apps = {}, {}
    for name, default in pairs(M.defaults) do
        local own = (type(chosen.keys) == "table" and chosen.keys or {})[name]
        if own == nil then own = (options.keys or {})[name] end
        if own == nil then own = default end
        keys[name] = as_list(own)
    end
    for _, app in ipairs(type(chosen.apps) == "table" and chosen.apps or options.apps or {}) do
        if type(app) == "table" and type(app.command) == "string" and app.command ~= "" then
            table.insert(apps, { name = tostring(app.name or app.command), command = app.command, keys = as_list(app.keys) })
        end
    end
    return { keys = keys, apps = apps }
end

function M.bind_all(set, displays, desktops)
    for _, bind in ipairs(bound) do bind:remove() end
    bound = {}
    local function bind(key, action, opts)
        local ok, handle = pcall(hl.bind, key, action, opts) -- a bad key must not take the others with it
        if ok and handle then table.insert(bound, handle) end
    end
    for name, action in pairs(actions(displays, desktops)) do
        for _, key in ipairs(set.keys[name]) do bind(key, action[1], action[2]) end
    end
    for number = 1, 10 do
        for _, key in ipairs(set.keys.desktop) do
            bind(key .. " + " .. number % 10, function() desktops.show(number) end)
        end
        for _, key in ipairs(set.keys.move_to_desktop) do
            bind(key .. " + " .. number % 10, hl.dsp.window.move({ workspace = number }))
        end
    end
    for _, app in ipairs(set.apps) do
        for _, key in ipairs(app.keys) do bind(key, hl.dsp.exec_cmd(app.command)) end
    end
end

-- ---- recording a new shortcut in the settings ----------------------------------------------------
-- All shortcuts rest meanwhile, otherwise Super + Q would open a program instead of being recorded.
-- Escape ends it, and so does the clock if the settings window is gone.
local recording = 0

function M.setup_recorder()
    hl.define_submap("hyprlink_record", function()
        hl.bind("ESCAPE", hl.dsp.submap("reset"), { non_consuming = true })
    end)
end

function M.record(on)
    recording = recording + 1
    local this = recording
    hl.dispatch(hl.dsp.submap(on and "hyprlink_record" or "reset"))
    if on then
        hl.timer(function()
            if this == recording then hl.dispatch(hl.dsp.submap("reset")) end
        end, { timeout = 15000, type = "oneshot" })
    end
end

return M
