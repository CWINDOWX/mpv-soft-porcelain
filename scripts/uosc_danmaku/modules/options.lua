local opt = require("mp.options")

-- 选项
options = {
    api_server = "",
    auto_load = false,
    autoload_local_danmaku = false,
    save_danmaku = false,
    user_agent = "mpv_danmaku/1.0",
    proxy = "",
    cookie_file = "",
    vf_fps = false,
    fps = "60/1.001",
    merge_tolerance = -1,
    history_path = "~~/danmaku-history.json",
    open_search_danmaku_menu_key = "Ctrl+d",
    show_danmaku_keyboard_key = "j",
    chConvert = 0,
    scrolltime = 15,
    fixtime = 5,
    fontname = "sans-serif",
    fontsize = 50,
    shadow = 0,
    bold = true,
    opacity = 0.7,
    displayarea = 0.85,
    outline = 1.0,
    max_screen_danmaku = 0,
    block_top = false,
    block_bottom = false,
    block_scroll = false,
    block_color = false,
    blacklist_path = "",
    message_anlignment = 7,
    message_x = 30,
    message_y = 30,
    title_replace = [[
       [{
           "rules": [{ "^〔(.-)〕": "%1"},{ "^.*《(.-)》": "%1" }],
       }]
    ]],
    excluded_path = [[
        []
    ]],
}

opt.read_options(options, mp.get_script_name(), function() end)

local utils_opt = require("mp.utils")
DANMAKU_STYLE_KEYS = {
    "fontname", "fontsize", "opacity", "displayarea", "scrolltime", "fixtime",
    "bold", "outline", "shadow", "max_screen_danmaku", "merge_tolerance", "chConvert",
    "block_top", "block_bottom", "block_scroll", "block_color",
}
-- 弹幕样式预设仅作用于视觉与过滤参数，绝不包含 fontname / chConvert（保护用户自选字体）
DANMAKU_PRESET_STYLE_KEYS = {
    "fontsize", "opacity", "displayarea", "scrolltime", "fixtime",
    "bold", "outline", "shadow", "max_screen_danmaku", "merge_tolerance",
    "block_top", "block_bottom", "block_scroll", "block_color",
}
DANMAKU_STYLE_DEFAULTS = {}
for _, k in ipairs(DANMAKU_STYLE_KEYS) do
    DANMAKU_STYLE_DEFAULTS[k] = options[k]
end

DANMAKU_STYLE_PATH = mp.command_native({"expand-path", "~~/saved-danmaku-style.json"})

-- 3 套固定精选预设（点击即生效，滑块任意微调自动保存至 saved-danmaku-style.json）
DANMAKU_STYLE_PRESETS = {
    {
        id = "comfort",
        title = "清爽",
        values = {
            fontsize = 36, opacity = 0.78, displayarea = 0.72, scrolltime = 13, fixtime = 5,
            bold = true, outline = 1.0, shadow = 0.5, max_screen_danmaku = 0, merge_tolerance = 5,
            block_top = false, block_bottom = false, block_scroll = false, block_color = false,
        },
    },
    {
        id = "soft",
        title = "护眼",
        values = {
            fontsize = 32, opacity = 0.55, displayarea = 0.50, scrolltime = 15, fixtime = 4,
            bold = false, outline = 0.8, shadow = 0.4, max_screen_danmaku = 40, merge_tolerance = 5,
            block_top = false, block_bottom = true, block_scroll = false, block_color = false,
        },
    },
    {
        id = "minimal",
        title = "极简",
        values = {
            fontsize = 30, opacity = 0.62, displayarea = 0.35, scrolltime = 14, fixtime = 4,
            bold = false, outline = 0.8, shadow = 0.4, max_screen_danmaku = 25, merge_tolerance = 8,
            block_top = true, block_bottom = true, block_scroll = false, block_color = true,
        },
    },
}

DANMAKU_ACTIVE_PRESET_ID = nil

function detect_active_danmaku_preset()
    for _, p in ipairs(DANMAKU_STYLE_PRESETS) do
        local match = true
        for _, k in ipairs(DANMAKU_PRESET_STYLE_KEYS) do
            local a = options[k]
            local b = p.values[k]
            if type(a) == "number" and type(b) == "number" then
                if math.abs(a - b) > 0.005 then match = false; break end
            elseif a ~= b then
                match = false; break
            end
        end
        if match then return p.id end
    end
    return nil
end

function find_danmaku_preset(id)
    for idx, p in ipairs(DANMAKU_STYLE_PRESETS) do
        if p.id == id then return p, idx end
    end
    return nil, nil
end

function save_danmaku_style()
    DANMAKU_ACTIVE_PRESET_ID = detect_active_danmaku_preset()
    local payload = {}
    for _, k in ipairs(DANMAKU_STYLE_KEYS) do
        payload[k] = options[k]
    end
    local f = io.open(DANMAKU_STYLE_PATH, "wb")
    if not f then return end
    f:write(utils_opt.format_json(payload) or "{}")
    f:close()
end

function load_saved_danmaku_style()
    local f = io.open(DANMAKU_STYLE_PATH, "rb")
    if not f then
        DANMAKU_ACTIVE_PRESET_ID = detect_active_danmaku_preset()
        return
    end
    local raw = f:read("*a")
    f:close()
    local parsed = raw and utils_opt.parse_json(raw)
    if type(parsed) == "table" then
        for _, k in ipairs(DANMAKU_STYLE_KEYS) do
            if parsed[k] ~= nil then
                options[k] = parsed[k]
            end
        end
    end
    DANMAKU_ACTIVE_PRESET_ID = detect_active_danmaku_preset()
end

load_saved_danmaku_style()

-- 弹幕 API 地址持久化（存于根目录 saved-danmaku-api.json，兼容迁移旧 _cache 路径）
DANMAKU_API_SERVERS_PATH = mp.command_native({"expand-path", "~~/saved-danmaku-api.json"})
local LEGACY_API_SERVERS_PATH = mp.command_native({"expand-path", "~~/_cache/danmaku-api-servers.json"})

local function is_local_or_private_host(host)
    if not host then return false end
    local h = host:lower():gsub(":%d+$", "")
    if h == "localhost" or h == "127.0.0.1" or h == "0.0.0.0" or h == "::1" or h:match("^%[::1%]$") then
        return true
    end
    if h:match("^10%.%d+%.%d+%.%d+$") or h:match("^192%.168%.%d+%.%d+$") then
        return true
    end
    local b = tonumber(h:match("^172%.(%d+)%.%d+%.%d+$"))
    if b and b >= 16 and b <= 31 then
        return true
    end
    return false
end

function normalize_api_server_url(raw)
    if type(raw) ~= "string" then return nil end
    local s = raw:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    s = s:gsub('^["\']+', ""):gsub('["\']+$', "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" or s:find("[%s%c]") then return nil end

    if not s:match("^https?://") then
        local first_seg = s:match("^([^/%?#]+)")
        if is_local_or_private_host(first_seg) then
            s = "http://" .. s
        else
            s = "https://" .. s
        end
    end

    s = s:gsub("[?#].*$", ""):gsub("/+$", "")
    local lower = s:lower()
    if lower:sub(-7) == "/api/v2" then
        s = s:sub(1, -8):gsub("/+$", "")
    end

    local scheme, rest = s:match("^(https?)://(.+)$")
    if not scheme or not rest then return nil end
    local host = rest:match("^([^/]+)")
    if not host or host == "" or host:find("[^%w%-%._:%[%]]") then
        return nil
    end
    if not host:find("[%.%:]") and host:lower() ~= "localhost" then
        return nil
    end
    return s
end

options.api_server = normalize_api_server_url(options.api_server) or ""

function has_api_server(url)
    return normalize_api_server_url(url ~= nil and url or options.api_server) ~= nil
end

function is_same_api_server(a, b)
    local na = normalize_api_server_url(a)
    local nb = normalize_api_server_url(b)
    if not na and not nb then return true end
    if not na or not nb then return false end
    return na:lower() == nb:lower()
end

function api_server_short_label(url, compact)
    local norm = normalize_api_server_url(url)
    if not norm then
        return "未配置"
    end
    local stripped = norm:gsub("^https?://", "")
    if compact and #stripped > 18 then
        return stripped:sub(1, 15) .. "…"
    end
    if #stripped > 38 then
        return stripped:sub(1, 35) .. "…"
    end
    return stripped
end

function save_api_server_config()
    local payload = {
        current = normalize_api_server_url(options.api_server) or "",
    }
    local tmp_path = DANMAKU_API_SERVERS_PATH .. ".tmp"
    local f = io.open(tmp_path, "wb")
    if f then
        f:write(utils_opt.format_json(payload) or "{}")
        f:close()
        os.remove(DANMAKU_API_SERVERS_PATH)
        if os.rename(tmp_path, DANMAKU_API_SERVERS_PATH) then
            return true
        end
    end
    local f2 = io.open(DANMAKU_API_SERVERS_PATH, "wb")
    if not f2 then return false end
    f2:write(utils_opt.format_json(payload) or "{}")
    f2:close()
    return true
end

function load_saved_api_server_config()
    local migrated = false
    local f = io.open(DANMAKU_API_SERVERS_PATH, "rb")
    if not f then
        f = io.open(LEGACY_API_SERVERS_PATH, "rb")
        if f then migrated = true end
    end
    if f then
        local raw = f:read("*a")
        f:close()
        local parsed = raw and utils_opt.parse_json(raw)
        if type(parsed) == "table" and parsed.current ~= nil then
            options.api_server = normalize_api_server_url(parsed.current) or ""
        end
    end
    if migrated then
        save_api_server_config()
    end
end

function load_saved_danmaku_player_prefs()
    local pref_path = mp.command_native({"expand-path", "~~/saved-player-prefs.json"})
    local f = io.open(pref_path, "rb")
    if not f then return end
    local raw = f:read("*a")
    f:close()
    local parsed = raw and utils_opt.parse_json(raw)
    if type(parsed) == "table" and type(parsed.danmaku_auto_load) == "boolean" then
        options.auto_load = parsed.danmaku_auto_load
    end
end

load_saved_api_server_config()
load_saved_danmaku_player_prefs()
