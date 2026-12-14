local opt = require("mp.options")

-- 选项
options = {
    -- 指定弹幕服务器地址，自定义服务需兼容 dandanplay 的 api
    api_server = "https://api.dandanplay.net",
    -- 指定 b 站和爱腾优的弹幕获取的兜底服务器地址，主要用于获取非动画弹幕
    -- 可用： https://api.danmu.icu，https://dmku.hls.one
    fallback_server = "https://api.danmu.icu",
    -- 设置 tmdb 的 API Key，用于获取非动画条目的中文信息(当搜索内容非中文时)
    -- 可以在 https://www.themoviedb.org 注册后去个人账号设置界面获取
    -- 注意：自定义此参数时还需要对获取到的 API Key 进行 base64 编码
    tmdb_api_key = "NmJmYjIxOTZkNzIyN2UyMTIzMGM3Y2YzZjQ4MDNkZGM=",
    auto_load = false,
    autoload_local_danmaku = false,
    autoload_for_url = false,
    save_danmaku = false,
    user_agent = "mpv_danmaku/1.0",
    proxy = "",
    -- 可选：向 HTTP 请求传递 cookie.txt 文件路径
    cookie_file = "",
    -- 使用 fps 视频滤镜，大幅提升弹幕平滑度。默认禁用
    vf_fps = false,
    -- 设置要使用的 fps 滤镜参数
    fps = "60/1.001",
    -- 指定合并重复弹幕的时间间隔的容差值，单位为秒。默认值: -1，表示禁用
    merge_tolerance = -1,
    -- 指定弹幕关联历史记录文件的路径，支持绝对路径和相对路径
    history_path = "~~/danmaku-history.json",
    open_search_danmaku_menu_key = "Ctrl+d",
    show_danmaku_keyboard_key = "j",
    -- 中文简繁转换。0-不转换，1-转换为简体，2-转换为繁体
    chConvert = 0,
    --滚动弹幕的显示时间
    scrolltime = 15,
    --固定弹幕的显示时间
    fixtime = 5,
    --字体
    fontname = "sans-serif",
    --字体大小 
    fontsize = 50,
    --字体阴影
    shadow = 0,
    --字体粗体
    bold = true,
    -- 透明度：0（完全透明）到 1（不透明）
    opacity = 0.7,
    --全部弹幕的显示范围(0.0-1.0)
    displayarea = 0.85,
    --描边 0-4
    outline = 1.0,
    -- 限制屏幕中同时显示的最大弹幕数量，0 表示不限制
    max_screen_danmaku = 0,
    -- 弹幕类型与颜色过滤（可在弹幕样式菜单中实时开关并自动保存）
    block_top = false,
    block_bottom = false,
    block_scroll = false,
    block_color = false,
    --指定弹幕屏蔽词文件路径(black.txt)，支持绝对路径和相对路径。文件内容以换行分隔
    --支持 lua 的正则表达式写法
    blacklist_path = "",
    --指定脚本相关消息显示的消息的对齐方式
    message_anlignment = 7,
    --指定脚本相关消息显示的消息的x轴坐标
    message_x = 30,
    --指定脚本相关消息显示的消息的y轴坐标
    message_y = 30,
    -- 自定义标题解析中的额外替换规则，内容格式为 JSON 字符串，替换模式为 lua 的 string.gsub 函数
    --! 注意：由于 mpv 的 lua 版本限制，自定义规则只支持形如 %n 的捕获组写法，即示例用法，不支持直接替换字符的写法
    title_replace = [[
       [{ 
           "rules": [{ "^〔(.-)〕": "%1"},{ "^.*《(.-)》": "%1" }],
       }]
    ]],
    -- 指定哈希匹配中需忽略的共享盘（挂载盘）的路径/目录。支持绝对路径和相对路径，多个路径用逗号分隔
    -- 示例：["X:", "Z:", "F:/Download/", "Download"]
    excluded_path = [[
        []
    ]],
}

opt.read_options(options, mp.get_script_name(), function() end)

-- 记录从配置文件读取的初始默认值，供样式菜单“恢复默认”使用
local utils_opt = require("mp.utils")
DANMAKU_STYLE_KEYS = {
    "fontname", "fontsize", "opacity", "displayarea", "scrolltime", "fixtime",
    "bold", "outline", "shadow", "max_screen_danmaku", "merge_tolerance", "chConvert",
    "block_top", "block_bottom", "block_scroll", "block_color",
}
DANMAKU_STYLE_DEFAULTS = {}
for _, k in ipairs(DANMAKU_STYLE_KEYS) do
    DANMAKU_STYLE_DEFAULTS[k] = options[k]
end

DANMAKU_STYLE_PATH = mp.command_native({"expand-path", "~~/saved-danmaku-style.json"})

function save_danmaku_style()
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
    if not f then return end
    local raw = f:read("*a")
    f:close()
    local parsed = raw and utils_opt.parse_json(raw)
    if type(parsed) ~= "table" then return end
    for _, k in ipairs(DANMAKU_STYLE_KEYS) do
        if parsed[k] ~= nil then
            options[k] = parsed[k]
        end
    end
end

load_saved_danmaku_style()

-- 弹幕 API 服务器列表与当前选择持久化（保存在 _cache/danmaku-api-servers.json）
DANMAKU_API_SERVERS_PATH = mp.command_native({"expand-path", "~~/_cache/danmaku-api-servers.json"})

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
    -- 剥离首尾常见包裹引号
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

    -- 去掉 query / fragment 与尾部斜杠
    s = s:gsub("[?#].*$", ""):gsub("/+$", "")
    -- 若用户误把 /api/v2 粘进了根地址，自动剥离，避免拼出 /api/v2/api/v2/...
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
    -- 公网域名或 IP 需包含点、冒号或为 localhost
    if not host:find("[%.%:]") and host:lower() ~= "localhost" then
        return nil
    end
    return s
end

DANMAKU_DEFAULT_API_SERVER = normalize_api_server_url(options.api_server) or "https://danmaku-api.152468.xyz"
options.api_server = DANMAKU_DEFAULT_API_SERVER
DANMAKU_SAVED_API_SERVERS = {}

function is_same_api_server(a, b)
    local na = normalize_api_server_url(a) or DANMAKU_DEFAULT_API_SERVER
    local nb = normalize_api_server_url(b) or DANMAKU_DEFAULT_API_SERVER
    return na:lower() == nb:lower()
end

function api_server_short_label(url, compact)
    local norm = normalize_api_server_url(url) or DANMAKU_DEFAULT_API_SERVER
    if compact and is_same_api_server(norm, DANMAKU_DEFAULT_API_SERVER) then
        return "默认中继"
    end
    local stripped = norm:gsub("^https?://", "")
    if compact and #stripped > 18 then
        return stripped:sub(1, 15) .. "…"
    end
    if #stripped > 34 then
        return stripped:sub(1, 31) .. "…"
    end
    return stripped
end

local function ensure_parent_dir(file_path)
    local dir = file_path:match("^(.*)[/\\][^/\\]+$")
    if not dir or dir == "" then return end
    if utils_opt.file_info(dir) then return end
    if package.config:sub(1, 1) == "\\" then
        mp.command_native({
            name = "subprocess",
            playback_only = false,
            capture_stdout = true,
            capture_stderr = true,
            args = { "cmd", "/c", "mkdir", dir },
        })
    else
        mp.command_native({
            name = "subprocess",
            playback_only = false,
            capture_stdout = true,
            capture_stderr = true,
            args = { "mkdir", "-p", dir },
        })
    end
end

function save_api_server_config()
    ensure_parent_dir(DANMAKU_API_SERVERS_PATH)
    local clean_saved = {}
    local seen = {}
    seen[DANMAKU_DEFAULT_API_SERVER:lower()] = true
    for _, item in ipairs(DANMAKU_SAVED_API_SERVERS) do
        local norm = normalize_api_server_url(item)
        if norm and not seen[norm:lower()] then
            seen[norm:lower()] = true
            table.insert(clean_saved, norm)
        end
    end
    DANMAKU_SAVED_API_SERVERS = clean_saved

    local payload = {
        current = normalize_api_server_url(options.api_server) or DANMAKU_DEFAULT_API_SERVER,
        saved = DANMAKU_SAVED_API_SERVERS,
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

function add_saved_api_server(raw_url)
    local norm = normalize_api_server_url(raw_url)
    if not norm then return nil end
    if not is_same_api_server(norm, DANMAKU_DEFAULT_API_SERVER) then
        local exists = false
        for i, item in ipairs(DANMAKU_SAVED_API_SERVERS) do
            if is_same_api_server(item, norm) then
                DANMAKU_SAVED_API_SERVERS[i] = norm
                exists = true
                break
            end
        end
        if not exists then
            table.insert(DANMAKU_SAVED_API_SERVERS, 1, norm)
            while #DANMAKU_SAVED_API_SERVERS > 12 do
                table.remove(DANMAKU_SAVED_API_SERVERS)
            end
        end
    end
    return norm
end

function remove_saved_api_server(raw_url)
    local norm = normalize_api_server_url(raw_url)
    if not norm or is_same_api_server(norm, DANMAKU_DEFAULT_API_SERVER) then
        return false
    end
    local removed = false
    for i = #DANMAKU_SAVED_API_SERVERS, 1, -1 do
        if is_same_api_server(DANMAKU_SAVED_API_SERVERS[i], norm) then
            table.remove(DANMAKU_SAVED_API_SERVERS, i)
            removed = true
        end
    end
    if removed then
        if is_same_api_server(options.api_server, norm) then
            options.api_server = DANMAKU_DEFAULT_API_SERVER
        end
        save_api_server_config()
    end
    return removed
end

function load_saved_api_server_config()
    local f = io.open(DANMAKU_API_SERVERS_PATH, "rb")
    if not f then return end
    local raw = f:read("*a")
    f:close()
    local parsed = raw and utils_opt.parse_json(raw)
    if type(parsed) ~= "table" then return end
    DANMAKU_SAVED_API_SERVERS = {}
    if type(parsed.saved) == "table" then
        local seen = {}
        seen[DANMAKU_DEFAULT_API_SERVER:lower()] = true
        for _, item in ipairs(parsed.saved) do
            local norm = normalize_api_server_url(item)
            if norm and not seen[norm:lower()] then
                seen[norm:lower()] = true
                table.insert(DANMAKU_SAVED_API_SERVERS, norm)
            end
        end
    end
    local cur = normalize_api_server_url(parsed.current)
    if cur then
        options.api_server = cur
        if not is_same_api_server(cur, DANMAKU_DEFAULT_API_SERVER) then
            add_saved_api_server(cur)
        end
    end
end

load_saved_api_server_config()
