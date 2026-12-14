-- Shared Windows WinINET system proxy reader for curl requests
local mp = require("mp")

local M = {}

local _ffi_state = nil
local _ffi_tried = false
local _cache = { ts = -999, server = nil }

local function is_local_url(url)
    if type(url) ~= "string" then return false end
    local host = url:match("^https?://([^/%?#]+)")
    if not host then return false end
    host = host:lower():gsub(":%d+$", "")
    if host == "localhost" or host == "127.0.0.1" or host == "0.0.0.0" or host == "::1" or host == "[::1]" then
        return true
    end
    if host:match("^10%.%d+%.%d+%.%d+$") or host:match("^192%.168%.%d+%.%d+$") then
        return true
    end
    local b = tonumber(host:match("^172%.(%d+)%.%d+%.%d+$"))
    return b ~= nil and b >= 16 and b <= 31
end

local function read_windows_system_proxy()
    if package.config:sub(1, 1) ~= "\\" then return nil end
    local now = mp.get_time()
    if (now - _cache.ts) < 3 then
        return _cache.server
    end
    _cache.ts = now
    _cache.server = nil

    if not _ffi_tried then
        _ffi_tried = true
        local ok, ffi = pcall(require, "ffi")
        if ok and ffi then
            pcall(ffi.cdef, [[
                long RegOpenKeyExA(uintptr_t hKey, const char* lpSubKey, unsigned long ulOptions, unsigned long samDesired, uintptr_t* phkResult);
                long RegQueryValueExA(uintptr_t hKey, const char* lpValueName, unsigned long* lpReserved, unsigned long* lpType, unsigned char* lpData, unsigned long* lpcbData);
                long RegCloseKey(uintptr_t hKey);
            ]])
            local ok2, adv = pcall(ffi.load, "advapi32")
            if ok2 and adv then
                _ffi_state = { ffi = ffi, adv = adv }
            end
        end
    end
    if not _ffi_state then return nil end

    local ffi, adv = _ffi_state.ffi, _ffi_state.adv
    local hkcu = ffi.cast("uintptr_t", 0x80000001)
    local hkey = ffi.new("uintptr_t[1]")
    if adv.RegOpenKeyExA(hkcu, "Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings", 0, 0x20019, hkey) ~= 0 then
        return nil
    end

    local enabled = ffi.new("unsigned int[1]")
    local elen = ffi.new("unsigned long[1]", 4)
    local qtype = ffi.new("unsigned long[1]")
    if adv.RegQueryValueExA(hkey[0], "ProxyEnable", nil, qtype, ffi.cast("unsigned char*", enabled), elen) == 0 and enabled[0] ~= 0 then
        local buf = ffi.new("unsigned char[1024]")
        local blen = ffi.new("unsigned long[1]", 1024)
        if adv.RegQueryValueExA(hkey[0], "ProxyServer", nil, qtype, buf, blen) == 0 and blen[0] > 1 then
            local raw = ffi.string(buf, blen[0] - 1):gsub("%z.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
            if raw ~= "" then
                _cache.server = raw
            end
        end
    end
    adv.RegCloseKey(hkey[0])
    return _cache.server
end

function M.resolve(target_url, explicit_proxy)
    if type(explicit_proxy) == "string" and explicit_proxy ~= "" then
        return explicit_proxy
    end
    if target_url and is_local_url(target_url) then
        return nil
    end
    for _, k in ipairs({ "HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy" }) do
        local v = os.getenv(k)
        if v and v ~= "" then return nil end
    end

    local raw = read_windows_system_proxy()
    if not raw or raw == "" then return nil end

    local want_scheme = (type(target_url) == "string" and target_url:lower():match("^(https?)://")) or "https"
    if raw:find("=", 1, true) then
        local map = {}
        for seg in raw:gmatch("[^;]+") do
            local k, v = seg:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
            if k and v and v ~= "" then
                map[k:lower()] = v
            end
        end
        local picked = map[want_scheme] or map["https"] or map["http"]
        if picked then
            return picked:find("://", 1, true) and picked or ("http://" .. picked)
        elseif map["socks"] then
            return map["socks"]:find("://", 1, true) and map["socks"] or ("socks5h://" .. map["socks"])
        end
        return nil
    end
    return raw:find("://", 1, true) and raw or ("http://" .. raw)
end

return M
