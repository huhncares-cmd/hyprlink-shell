-- Where the screens stand on the desk (bar > Displays), and mirroring. Every set of connected
-- screens has its own arrangement, so the dock at work and the TV at home do not get in each
-- other's way. They are kept outside the config: they belong to this desk, not to the dotfiles.

local M = {}

local state = os.getenv("XDG_STATE_HOME") or ""
if state == "" then state = os.getenv("HOME") .. "/.local/state" end
M.folder = state .. "/hyprlink-shell"
M.file = M.folder .. "/displays.lua"

local specs = {}                -- mode, scale, default position … by connector, [""] for all others
local favourites = {}           -- connectors to prefer as the primary screen
local changed = function() end
local placed = {}               -- position each screen was last given
local off = {}                  -- screens switched off with switch_off()

-- Screens in use. Mirrors are only in the list of all monitors, next to those that are off.
function M.screens(include_mirrors)
    local out = {}
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if m.name ~= "FALLBACK" and m.enabled and (include_mirrors or not m.is_mirror) then
            table.insert(out, m)
        end
    end
    return out
end

function M.is_built_in(name)
    return name:match("^eDP") ~= nil or name:match("^LVDS") ~= nil
end

-- The built-in panel always has the same connector. Every other screen is recognised by its
-- description, because a dock hands out new connector names. Two equal screens need both.
local function identify(screens)
    local seen, ids = {}, {}
    for _, s in ipairs(screens) do
        local text = s.description or ""
        seen[text] = (seen[text] or 0) + 1
    end
    for _, s in ipairs(screens) do
        local text = s.description or ""
        if text == "" or M.is_built_in(s.name) then
            ids[s.name] = s.name
        else
            ids[s.name] = seen[text] > 1 and text .. " (" .. s.name .. ")" or text
        end
    end
    return ids
end

-- Screens in use, plus `extra`: the laptop panel is asked for right before it is switched on.
local function connected(extra)
    local out = M.screens(true)
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if m.name == extra and not m.enabled then table.insert(out, m) end
    end
    return out
end

-- Only data is accepted from the file: it gets no functions to call.
local function load_all()
    local chunk = loadfile(M.file, "t", {})
    local ok, all = pcall(chunk or error)
    return ok and type(all) == "table" and all or {}
end

local function find(all, ids)
    for index, arrangement in ipairs(all) do
        local missing = {}
        for _, id in pairs(ids) do missing[id] = true end
        local same = true
        for id in pairs(arrangement) do
            same = same and missing[id] == true
            missing[id] = nil
        end
        if same and next(missing) == nil then return index end
    end
    return nil
end

-- What is saved for the screens in use, by connector: { ["DP-4"] = { x, y, primary, desktops }, … }.
-- nil if these screens were never arranged. `extra` as in connected().
function M.arrangement(extra)
    local ids = identify(connected(extra))
    local all = load_all()
    local index = find(all, ids)
    if not index then return nil end
    local out = {}
    for name, id in pairs(ids) do
        local place = all[index][id]
        if type(place) == "table" then
            local desktops = math.tointeger(place.desktops)
            out[name] = {
                x = math.tointeger(place.x),
                y = math.tointeger(place.y),
                primary = place.primary == true or nil,
                desktops = desktops and desktops >= 1 and desktops <= 10 and desktops or nil,
            }
        end
    end
    return out
end

-- Saved place of a screen as Hyprland wants it ("1920x0"), nil if there is none.
function M.position(name)
    local place = (M.arrangement(name) or {})[name]
    return place and place.x and place.y and string.format("%dx%d", place.x, place.y) or nil
end

-- The primary screen: the one chosen for these screens, else a favourite of hyprland.lua, else the
-- first one that is not the laptop itself.
function M.primary()
    local screens, places = M.screens(), M.arrangement() or {}
    local on = {}
    for _, m in ipairs(screens) do on[m.name] = true end
    for name, place in pairs(places) do
        if place.primary and on[name] then return name end
    end
    for _, name in ipairs(favourites) do
        if on[name] then return name end
    end
    for _, m in ipairs(screens) do
        if not M.is_built_in(m.name) then return m.name end
    end
    return screens[1] and screens[1].name
end

-- Written next to the file and moved over it, so a crash never leaves half a file behind.
local function write_all(all)
    local lines = {
        "-- Written by the shell (bar > Displays). One entry for every set of screens you arranged.",
        "return {",
    }
    for _, arrangement in ipairs(all) do
        local ids = {}
        for id in pairs(arrangement) do table.insert(ids, id) end
        table.sort(ids)
        table.insert(lines, "    {")
        for _, id in ipairs(ids) do
            local place = arrangement[id]
            table.insert(lines, string.format("        [%q] = { x = %d, y = %d%s%s },", id, place.x, place.y,
                place.primary and ", primary = true" or "",
                place.desktops and string.format(", desktops = %d", place.desktops) or ""))
        end
        table.insert(lines, "    },")
    end
    table.insert(lines, "}\n")
    local new = M.file .. ".new"
    local f = io.open(new, "w")
    if not f then
        os.execute("mkdir -p '" .. M.folder:gsub("'", "'\\''") .. "'")
        f = assert(io.open(new, "w"))
    end
    assert(f:write(table.concat(lines, "\n")))
    assert(f:close())
    assert(os.rename(new, M.file))
end

-- Remembers the places of all connected screens: { ["eDP-1"] = { x = 1920, y = 0 }, ... }
function M.save(places)
    local ids, arrangement, before = identify(connected()), {}, M.arrangement() or {}
    for name, id in pairs(ids) do
        local place = places[name] or error("No place given for " .. name)
        local x, y = math.tointeger(place.x), math.tointeger(place.y)
        assert(x and y and math.abs(x) < 100000 and math.abs(y) < 100000, "Bad place for " .. name)
        local old = before[name] or {}
        arrangement[id] = { x = x, y = y, primary = old.primary, desktops = old.desktops }
    end
    local all = load_all()
    all[find(all, ids) or #all + 1] = arrangement
    write_all(all)
end

-- Chosen in the shell: set("DP-4", "primary", true), set("eDP-1", "desktops", 3).
function M.set(name, field, value)
    local places = M.arrangement()
    if not places then -- never arranged: they stay where they are
        places = {}
        for _, m in ipairs(M.screens(true)) do places[m.name] = { x = m.x, y = m.y } end
        M.save(places)
    end
    local ids, all = identify(connected()), load_all()
    local arrangement = all[find(all, ids)]
    local place = arrangement[ids[name] or error("No screen " .. name)]
    if field == "primary" then
        for _, other in pairs(arrangement) do other.primary = nil end
        place.primary = true
    elseif field == "desktops" then
        place.desktops = math.max(1, math.min(10, math.tointeger(value) or 1))
    end
    write_all(all)
    changed()
end

local function wanted_position(name)
    local spec = specs[name] or specs[""] or {}
    return M.position(name) or spec.position or "auto-right"
end

-- Switches a screen on, at its place and with its own picture. What is not set here stays as in
-- an earlier hl.monitor rule for the same connector.
function M.switch_on(name)
    local rule = {}
    for field, value in pairs(specs[name] or specs[""] or {}) do rule[field] = value end
    off[name] = nil
    placed[name] = wanted_position(name)
    rule.output, rule.disabled, rule.position = name, false, placed[name]
    rule.mirror = "" -- a screen keeps mirroring until it is told otherwise
    hl.monitor(rule)
end

-- Switches a screen off until switch_on(), also when other screens come and go in the meantime.
function M.switch_off(name)
    off[name] = true
    hl.monitor({ output = name, disabled = true })
end

-- Screens that are at their place already are left alone.
function M.move_to_places()
    for _, m in ipairs(M.screens()) do
        if not off[m.name] and wanted_position(m.name) ~= (placed[m.name] or "auto-right") then
            M.switch_on(m.name)
        end
    end
end

local function notify(title, text)
    hl.exec_cmd(string.format([[notify-send -a "Hyprland" -u low "%s" "%s"]], title, text))
end

-- Called by the shell after a screen was dragged.
function M.arrange(places)
    M.save(places)
    M.move_to_places()
    changed()
end

-- Presentation mode: all screens show the picture of one, or stand side by side again. The laptop
-- panel is the source while it is on (projector, TV), otherwise the largest screen.
function M.toggle_mirror()
    local all, extended = M.screens(true), true
    for _, m in ipairs(all) do
        if m.is_mirror then
            M.switch_on(m.name)
            extended = false
        end
    end
    if not extended then
        changed()
        notify("Display Mode: Extend", "Displays are extended side by side again.")
        return
    end
    if #all < 2 then
        notify("Presentation Mode", "Only one display is on. Connect another one, or open the lid.")
        return
    end

    local source = all[1]
    for _, m in ipairs(all) do
        local larger = m.width * m.height > source.width * source.height
        if M.is_built_in(m.name) or (larger and not M.is_built_in(source.name)) then source = m end
    end
    for _, m in ipairs(all) do
        if m.name ~= source.name then hl.monitor({ output = m.name, mirror = source.name }) end
    end
    changed()
    notify("Presentation Mode: Mirror", "All displays are mirroring " .. source.name .. ".")
end

-- `monitors`: rules by connector as in hl.monitor, without `output`; [""] is for all others.
-- `primary`: connectors to prefer as the primary screen. `on_change`: called when something here
-- changed the screens.
function M.setup(monitors, primary, on_change)
    specs, changed = monitors or {}, on_change or changed
    favourites = type(primary) == "string" and { primary } or primary or {}
    for name, spec in pairs(specs) do
        if name ~= "" then
            M.switch_on(name)
        else
            local rule = { output = "", mode = "preferred", scale = "auto", position = "auto-right" }
            for field, value in pairs(spec) do rule[field] = value end
            hl.monitor(rule)
        end
    end
    M.move_to_places()
end

return M
