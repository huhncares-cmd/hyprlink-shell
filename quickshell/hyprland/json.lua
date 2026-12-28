-- Reads the settings of the shell and writes what the shell wants to know. Hyprland's Lua has no JSON.

local M = {}

local escapes = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
local words = { ["true"] = true, ["false"] = false }

-- Value of a JSON text, or nil when it is broken.
function M.decode(text)
    local pos = 1
    local value

    local function peek()
        pos = text:find("%S", pos) or #text + 1
        return text:sub(pos, pos)
    end
    local function expect(char)
        if peek() ~= char then error("expected " .. char) end
        pos = pos + 1
    end
    local function unicode()
        local code = tonumber(text:match("^%x%x%x%x", pos) or error("bad escape"), 16)
        pos = pos + 4
        return code
    end
    local function text_value()
        expect('"')
        local out = {}
        while true do
            local stop = text:find('["\\]', pos) or error("open string")
            table.insert(out, text:sub(pos, stop - 1))
            pos = stop + 1
            if text:sub(stop, stop) == '"' then return table.concat(out) end
            local char = text:sub(pos, pos)
            pos = pos + 1
            if char == "u" then
                local code = unicode()
                if code >= 0xD800 and code < 0xDC00 and text:sub(pos, pos + 1) == "\\u" then
                    pos = pos + 2
                    code = 0x10000 + (code - 0xD800) * 0x400 + (unicode() - 0xDC00)
                end
                table.insert(out, utf8.char(code))
            else
                table.insert(out, escapes[char] or error("bad escape"))
            end
        end
    end
    -- Members up to `close`; `member` reads one of them into the table.
    local function members(close, member)
        local out = {}
        pos = pos + 1
        if peek() ~= close then
            repeat
                member(out)
                local more = peek() == ","
                if more then pos = pos + 1 end
            until not more
        end
        expect(close)
        return out
    end

    function value()
        local char = peek()
        if char == '"' then return text_value() end
        if char == "[" then return members("]", function(out) table.insert(out, value()) end) end
        if char == "{" then
            return members("}", function(out)
                local key = text_value()
                expect(":")
                out[key] = value()
            end)
        end
        local word = text:match("^%a+", pos)
        if word then
            pos = pos + #word
            if word ~= "null" and words[word] == nil then error("unknown word") end
            return words[word]
        end
        local number = text:match("^-?[%d.eE+-]+", pos) or error("no value")
        pos = pos + #number
        return math.tointeger(tonumber(number)) or tonumber(number) or error("bad number")
    end

    local ok, result = pcall(function()
        local out = value()
        assert(peek() == "", "text after the value")
        return out
    end)
    return ok and result or nil
end

-- Marks a table as a list, so that an empty one becomes [].
function M.list(items)
    return setmetatable(items, { list = true })
end

function M.encode(value)
    if type(value) == "table" then
        local meta, out = getmetatable(value), {}
        if #value > 0 or (meta and meta.list) then
            for _, item in ipairs(value) do table.insert(out, M.encode(item)) end
            return "[" .. table.concat(out, ",") .. "]"
        end
        for key, item in pairs(value) do table.insert(out, M.encode(tostring(key)) .. ":" .. M.encode(item)) end
        table.sort(out)
        return "{" .. table.concat(out, ",") .. "}"
    end
    if type(value) == "string" then
        return '"' .. value:gsub('[%c"\\]', function(char) return string.format("\\u%04x", char:byte()) end) .. '"'
    end
    return tostring(value)
end

-- Content of a JSON file as a table, empty when there is none.
function M.read(path)
    local f = io.open(path, "r")
    if not f then return {} end
    local data = M.decode(f:read("a") or "")
    f:close()
    return type(data) == "table" and data or {}
end

return M
