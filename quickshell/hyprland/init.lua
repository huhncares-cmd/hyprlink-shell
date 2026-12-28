-- The Hyprland side of the shell: screens, desktops, shortcuts, the laptop lid, blur and the windows
-- of HyprLink. One line in hyprland.lua, below your own hl.monitor rules, brings all of it and what
-- comes with later versions:
--
--     require("~/.config/quickshell/hyprland").setup()
--
-- The rest is done in the settings of the shell (Super + I). Options here are the starting point for
-- them; README.md lists them all.

local M = {}

local folder = debug.getinfo(1, "S").source:match("^@(.*/)")
local json = require(folder .. "json.lua")
local keys = require(folder .. "keys.lua")
local lid = require(folder .. "lid.lua")
M.displays = require(folder .. "displays.lua")
M.desktops = require(folder .. "desktops.lua")
M.keys = keys

local options = {}
local shortcuts = {}

local function settings_file()
    local config = os.getenv("XDG_CONFIG_HOME") or ""
    if config == "" then config = os.getenv("HOME") .. "/.config" end
    return config .. "/hyprlink-shell/settings.json"
end

-- `chosen` in front of what hyprland.lua says, value by value.
local function merged(chosen, given)
    local out = {}
    for key, value in pairs(type(given) == "table" and given or {}) do out[key] = value end
    for key, value in pairs(type(chosen) == "table" and chosen or {}) do out[key] = value end
    return out
end

local function read_settings()
    local chosen = json.read(settings_file())
    M.desktops.configure(M.displays, merged(chosen.desktops, options.desktops))
    lid.configure(M.displays, merged(chosen.lid, options.lid))
    shortcuts = keys.resolve(chosen, options)
end

-- ---- what the shell shows: Desk.qml reads this file ------------------------------------------------
local published = ""

local function state_file()
    local runtime, instance = os.getenv("XDG_RUNTIME_DIR"), os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
    return runtime and instance and runtime .. "/hypr/" .. instance .. "/hyprlink-shell.json"
end

local function publish()
    local path = state_file()
    if not path then return end
    local own = {}
    for _, range in ipairs(M.desktops.ranges() or {}) do
        local numbers = json.list({})
        for i = range.first, range.last do table.insert(numbers, i) end
        own[range.name] = numbers
    end
    local key_lists, apps = {}, json.list({})
    for name, list in pairs(shortcuts.keys) do key_lists[name] = json.list(list) end
    for _, app in ipairs(shortcuts.apps) do
        table.insert(apps, { name = app.name, command = app.command, keys = json.list(app.keys) })
    end
    local text = json.encode({
        primary = M.displays.primary() or "",
        shared = M.desktops.shared(),
        count = M.desktops.count(),
        desktops = own,
        laptop = lid.is_laptop(),
        lid = lid.options(),
        keys = key_lists,
        apps = apps,
    }) .. "\n"
    if text == published then return end
    local f = io.open(path, "w")
    if not f then return end
    f:write(text)
    f:close()
    published = text
end

-- ---- screens come and go -----------------------------------------------------------------------------
local function arrange()
    M.desktops.apply()
    M.displays.move_to_places()
    publish()
end

local function soon(fn, ms)
    hl.timer(fn, { timeout = ms or 300, type = "oneshot" })
end

local function refresh(closed)
    if lid.sync(closed) then soon(arrange) end
    arrange()
end

-- Called by the shell when its settings changed.
function M.reload()
    read_settings()
    keys.bind_all(shortcuts, M.displays, M.desktops)
    refresh()
end

local function add_rules()
    for _, part in ipairs({ "bar", "popup" }) do
        hl.layer_rule({
            name = "quickshell-" .. part .. "-blur",
            match = { namespace = "quickshell-" .. part },
            blur = true,
            ignore_alpha = 0.3,
        })
    end
    hl.window_rule({
        name = "HyprLink shell settings",
        match = { title = "^Shell Settings$" },
        float = true,
        center = true,
    })
    hl.window_rule({
        name = "HyprLink scrcpy Phone Mirror",
        match = { class = "^(scrcpy)$" },
        float = true,
        center = true,
    })
    hl.window_rule({
        name = "HyprLink Desktop Companion",
        match = { title = "^HyprLink$" },
        float = true,
        center = true,
        size = { 900, 620 },
    })
end

function M.setup(given)
    options = given or {}
    hyprlink_shell = M -- global: the shell reaches it with `hyprctl eval`
    read_settings()
    M.displays.setup(options.monitors, options.primary, function() soon(refresh) end)
    lid.at_load()
    M.desktops.apply()
    keys.setup_recorder()
    keys.bind_all(shortcuts, M.displays, M.desktops)
    add_rules()
    publish()

    hl.on("hyprland.start", function() refresh() end)
    hl.on("config.unload", function() os.remove(state_file() or "") end) -- the next config may be without this
    hl.on("config.reloaded", function() soon(refresh) end) -- those that were mirrors until now
    hl.on("monitor.removed", function() soon(refresh) end) -- at the event itself it is still in the list
    hl.on("monitor.added", function()
        refresh()
        soon(refresh, 1000) -- a dock takes a moment until all its screens are there
    end)
    hl.bind("switch:on:Lid Switch", function()
        lid.lock()
        refresh(true)
    end, { locked = true })
    hl.bind("switch:off:Lid Switch", function() refresh(false) end, { locked = true })
    hl.bind("switch:Lid Switch", function() refresh() end, { locked = true })
    if options.autostart ~= false then
        hl.on("hyprland.start", function() hl.exec_cmd("quickshell") end)
    end
    return M
end

return M
