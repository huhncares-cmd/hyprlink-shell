-- Desktops (Hyprland calls them workspaces): every screen has its own, or all screens share them.

local M = {}

local displays
local conf = {}
local rules = {}    -- what ties a desktop to its screen, by number

-- Shared desktops are how Hyprland works by itself, so that is what you get without a choice.
function M.configure(displays_module, options)
    displays = displays_module
    conf = {
        shared = options.shared ~= false,
        count = options.count or 5,             -- shared: this many in all
        primary = options.primary or 5,         -- otherwise: on the primary screen …
        others = options.others or 2,           -- … and on each other one
    }
end

function M.shared()
    return conf.shared
end

function M.count()
    return conf.count
end

-- { { name = "DP-4", first = 1, last = 5 }, … }: the primary screen, the laptop, then the others from
-- left to right. nil while desktops are shared.
function M.ranges()
    if conf.shared then return nil end
    local primary, places = displays.primary(), displays.arrangement()
    local screens = displays.screens()
    -- A laptop panel that is off keeps its numbers, so those of the others do not change with the lid.
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if displays.is_built_in(m.name) and not m.enabled then table.insert(screens, m) end
    end
    local function rank(m)
        return m.name == primary and 0 or displays.is_built_in(m.name) and 1 or 2
    end
    table.sort(screens, function(a, b)
        if rank(a) ~= rank(b) then return rank(a) < rank(b) end
        if a.x ~= b.x then return a.x < b.x end
        return a.name < b.name
    end)
    local out, first = {}, 1
    for _, m in ipairs(screens) do
        local own = places and places[m.name] and places[m.name].desktops
        local count = own or (m.name == primary and conf.primary or conf.others)
        if m.enabled then table.insert(out, { name = m.name, first = first, last = first + count - 1 }) end
        first = first + count
    end
    return out
end

local function range_of(name)
    for _, range in ipairs(M.ranges() or {}) do
        if range.name == name then return range end
    end
    return nil
end

-- Ties the desktops to their screens and lets go of those that no screen needs any more: they
-- disappear once they are empty. While they are shared, only the first one has a place.
function M.apply()
    local ranges, last, places = M.ranges() or {}, 0, {}
    if #ranges == 0 and not conf.shared then return end -- no screen right now
    for _, range in ipairs(ranges) do
        for i = range.first, range.last do
            places[i] = { monitor = range.name, default = i == range.first, persistent = true }
        end
        last = range.last
    end
    if conf.shared then
        for name, place in pairs(displays.arrangement() or {}) do
            if place.primary then places[1] = { monitor = name, default = true, persistent = false } end
        end
    end
    for i, rule in pairs(rules) do
        if not places[i] and rule:is_enabled() then rule:set_enabled(false) end
    end
    for i, place in pairs(places) do
        if rules[i] and not rules[i]:is_enabled() then rules[i]:set_enabled(true) end
        place.workspace = tostring(i)
        rules[i] = hl.workspace_rule(place)
    end

    -- With one screen left, do not stay on a desktop that belonged to another one.
    if #ranges == 1 then
        local monitor = hl.get_active_monitor()
        local current = monitor and monitor.active_workspace and monitor.active_workspace.id
        if current and current > last then hl.dispatch(hl.dsp.focus({ workspace = 1 })) end
    end
end

-- Shows a desktop on the screen it belongs to, or on the current one while they are shared.
function M.show(number)
    if conf.shared then
        hl.dispatch(hl.dsp.focus({ workspace = number, on_current_monitor = true }))
        return
    end
    for _, range in ipairs(M.ranges()) do
        if number >= range.first and number <= range.last then
            hl.dispatch(hl.dsp.focus({ monitor = range.name }))
        end
    end
    hl.dispatch(hl.dsp.focus({ workspace = number }))
end

-- Next (1) or previous (-1) desktop of the current screen, from the last one back to the first.
function M.cycle(step)
    local monitor = hl.get_active_monitor()
    if not monitor then return end
    local range = conf.shared and { first = 1, last = conf.count } or range_of(monitor.name)
    if not range then return end
    local count = range.last - range.first + 1
    local current = monitor.active_workspace and monitor.active_workspace.id or range.first
    if current < range.first or current > range.last then current = range.first end

    local elsewhere = {}    -- shared: do not take a desktop away from another screen
    for _, m in ipairs(displays.screens()) do
        if m.name ~= monitor.name and m.active_workspace then elsewhere[m.active_workspace.id] = true end
    end
    for i = 1, count do
        local number = range.first + (current - range.first + step * i) % count
        if not elsewhere[number] then
            hl.dispatch(hl.dsp.focus({ workspace = number, on_current_monitor = conf.shared or nil }))
            return
        end
    end
end

return M
