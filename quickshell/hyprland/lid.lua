-- Laptop lid: closing it switches the panel off while there is another screen, and locks.

local M = {}

local displays
local conf = {}

function M.configure(displays_module, options)
    displays = displays_module
    conf = { screen_off = options.screen_off ~= false, lock = options.lock ~= false }
end

function M.options()
    return conf
end

function M.is_laptop()
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if displays.is_built_in(m.name) then return true end
    end
    return false
end

local function is_closed()
    for _, name in ipairs({ "LID", "LID0" }) do
        local f = io.open("/proc/acpi/button/lid/" .. name .. "/state", "r")
        if f then
            local text = f:read("a") or ""
            f:close()
            return text:lower():find("closed") ~= nil
        end
    end
    return false
end

-- Name of the panel (nil on a desktop computer), whether it is on and whether there is another screen.
local function look()
    local panel, on, others = nil, false, false
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if displays.is_built_in(m.name) then
            panel, on = m.name, m.enabled and not m.is_mirror
        end
    end
    for _, m in ipairs(displays.screens(true)) do
        others = others or not displays.is_built_in(m.name)
    end
    return panel, on, others
end

-- Switches the panel on or off if it has to change, and says whether it did. `closed` is what the
-- switch reports, otherwise the kernel is asked. As the only screen the panel stays on: closing the
-- lid suspends the laptop then, and without any screen the lock screen came back black.
function M.sync(closed)
    if closed == nil then closed = is_closed() end
    local panel, on, others = look()
    if not panel then return false end
    local want = not (closed and others and conf.screen_off)
    if want == on then return false end
    if want then displays.switch_on(panel) else displays.switch_off(panel) end
    return true
end

-- While the config is read: a closed laptop must not light up at every reload.
function M.at_load()
    local panel, _, others = look()
    if panel and others and conf.screen_off and is_closed() then displays.switch_off(panel) end
end

-- hypridle locks before the laptop sleeps, so it is asked first.
function M.lock()
    if conf.lock then
        hl.exec_cmd("pidof hypridle >/dev/null && loginctl lock-session || pidof hyprlock >/dev/null || hyprlock")
    end
end

return M
