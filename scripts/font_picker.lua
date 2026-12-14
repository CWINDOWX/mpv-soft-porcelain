--[[
    独立字体选择器（支持界面字体与弹幕字体各自自由切换 + 搜索系统已安装字体 + 持久化保存）
    - 界面字体：script-message-to font_picker open-ui-font（持久化到 ~~/saved-ui-font.json）
    - 弹幕字体：script-message-to font_picker open-danmaku-font（调用 uosc_danmaku 实时保存）
    - 系统字体列表缓存于 ~~/_cache/system-fonts.json，下次启动秒开并在后台静默刷新
]]

local mp = require("mp")
local utils = require("mp.utils")

local DEFAULT_FONT = "Microsoft YaHei UI"
local UI_FONT_STATE_PATH = mp.command_native({"expand-path", "~~/saved-ui-font.json"})
local CACHE_DIR = mp.command_native({"expand-path", "~~/_cache"})
local FONT_CACHE_PATH = mp.command_native({"expand-path", "~~/_cache/system-fonts.json"})

local cached_system_fonts = nil
local refreshed_this_session = false
local loading_system_fonts = false
local pending_callbacks = {}
local current_dm_font = DEFAULT_FONT

local function load_saved_ui_font()
    local f = io.open(UI_FONT_STATE_PATH, "rb")
    if not f then return nil end
    local raw = f:read("*a")
    f:close()
    if not raw or raw == "" then return nil end
    local parsed = utils.parse_json(raw)
    if type(parsed) == "table" and type(parsed.font) == "string" and parsed.font ~= "" then
        return parsed.font
    end
    return nil
end

local function save_ui_font(font)
    local payload = utils.format_json({ font = font })
    if not payload then return end
    local f = io.open(UI_FONT_STATE_PATH, "wb")
    if f then
        f:write(payload)
        f:close()
    end
end

local function load_saved_danmaku_font()
    local path = mp.command_native({"expand-path", "~~/saved-danmaku-style.json"})
    local f = io.open(path, "rb")
    if not f then return current_dm_font end
    local raw = f:read("*a")
    f:close()
    local parsed = raw and utils.parse_json(raw) or nil
    if type(parsed) == "table" and type(parsed.fontname) == "string" and parsed.fontname ~= "" then
        current_dm_font = parsed.fontname
    end
    return current_dm_font
end

local function build_font_index(list)
    local seen = {}
    local clean = {}
    for _, item in ipairs(list) do
        if type(item) == "string" and item ~= "" and not seen[item] then
            seen[item] = true
            table.insert(clean, item)
        end
    end
    table.sort(clean, function(a, b) return a:lower() < b:lower() end)
    return { list = clean, set = seen }
end

local function font_lists_equal(a, b)
    if not a or not b then return false end
    if #a.list ~= #b.list then return false end
    for i = 1, #a.list do
        if a.list[i] ~= b.list[i] then return false end
    end
    return true
end

local function load_disk_font_cache()
    local f = io.open(FONT_CACHE_PATH, "rb")
    if not f then return nil end
    local raw = f:read("*a")
    f:close()
    if not raw or raw == "" then return nil end
    local parsed = utils.parse_json(raw)
    if type(parsed) == "table" and type(parsed.fonts) == "table" and #parsed.fonts > 0 then
        return build_font_index(parsed.fonts)
    end
    return nil
end

local function save_disk_font_cache(list)
    if type(list) ~= "table" or #list == 0 then return end
    local payload = utils.format_json({ fonts = list })
    if not payload then return end
    local f = io.open(FONT_CACHE_PATH, "wb")
    if not f then
        -- Ensure ~~/_cache directory exists before retrying
        mp.command_native({
            name = "subprocess",
            playback_only = false,
            args = { "cmd", "/c", "mkdir", CACHE_DIR },
        })
        f = io.open(FONT_CACHE_PATH, "wb")
    end
    if f then
        f:write(payload)
        f:close()
    end
end

local function scan_system_fonts_async(cb)
    if cb then table.insert(pending_callbacks, cb) end
    if loading_system_fonts then return end
    loading_system_fonts = true

    local ps_cmd = "[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; "
        .. "Add-Type -AssemblyName System.Drawing; "
        .. "(New-Object System.Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name }"

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
        args = { "powershell", "-NoProfile", "-NonInteractive", "-Command", ps_cmd },
    }, function(success, res)
        loading_system_fonts = false
        refreshed_this_session = true
        local raw_list = {}
        if success and res and res.status == 0 and type(res.stdout) == "string" then
            for line in res.stdout:gmatch("[^\r\n]+") do
                local name = line:gsub("^%s+", ""):gsub("%s+$", "")
                if name ~= "" then
                    table.insert(raw_list, name)
                end
            end
        end

        local fresh = build_font_index(raw_list)
        local changed = not font_lists_equal(cached_system_fonts, fresh)
        if #fresh.list > 0 then
            cached_system_fonts = fresh
            if changed then
                save_disk_font_cache(fresh.list)
            end
        elseif not cached_system_fonts then
            cached_system_fonts = fresh
        end

        local cbs = pending_callbacks
        pending_callbacks = {}
        for _, fn in ipairs(cbs) do fn(cached_system_fonts, changed) end
    end)
end

local active_return_tab = { ui = nil, dm = nil }

local function build_menu_props(mode, active_font, sys_fonts)
    local is_ui = (mode == "ui")
    local cmd_name = is_ui and "set-ui-font" or "set-danmaku-font"
    local items = {}
    local added = {}

    local function push_font(font_id, title, hint, separator)
        if added[font_id] then return end
        added[font_id] = true
        local is_active = (active_font == font_id)
        table.insert(items, {
            title = title,
            hint = is_active and "当前" or hint,
            active = is_active,
            bold = is_active,
            separator = separator,
            value = { "script-message-to", "font_picker", cmd_name, font_id },
        })
    end

    -- 1. Default reset entry
    local is_custom = (active_font and active_font ~= "" and active_font ~= DEFAULT_FONT)
    push_font(DEFAULT_FONT, "系统默认", "默认", not is_custom)

    -- 2. Current custom font if not default
    if is_custom then
        push_font(active_font, active_font, "自定义", true)
    end

    -- 3. Full installed system fonts (searchable)
    local has_sys = sys_fonts and #sys_fonts.list > 0
    if has_sys then
        for _, name in ipairs(sys_fonts.list) do
            push_font(name, name, "", false)
        end
    else
        table.insert(items, {
            title = "扫描字体…",
            muted = true,
            selectable = false,
        })
    end

    local props = {
        type = is_ui and "font_picker_ui" or "font_picker_dm",
        title = is_ui and "界面字体" or "弹幕字体",
        search_style = "on_demand",
        items = items,
    }
    local ret_tab = active_return_tab[mode]
    if ret_tab and ret_tab ~= "" then
        props.on_close = { "script-message-to", "settings_center", "return-from-sub", ret_tab }
    end
    return props
end

local function open_font_menu(mode, action, return_tab)
    local is_ui = (mode == "ui")
    local menu_type = is_ui and "font_picker_ui" or "font_picker_dm"
    if action ~= "update-menu" then
        active_return_tab[mode] = (type(return_tab) == "string" and return_tab ~= "") and return_tab or nil
    end
    local active_font = is_ui
        and (mp.get_property("osd-font") or DEFAULT_FONT)
        or load_saved_danmaku_font()
    local uosc_action = action or "open-menu"

    if not cached_system_fonts then
        cached_system_fonts = load_disk_font_cache()
    end

    -- Immediately show cached list (instant on repeat runs) or loading placeholder
    mp.commandv("script-message-to", "uosc", uosc_action,
        utils.format_json(build_menu_props(mode, active_font, cached_system_fonts)))

    -- Refresh in background once per session; only update menu if still open and list changed
    if not refreshed_this_session then
        local had_cache = (cached_system_fonts ~= nil and #cached_system_fonts.list > 0)
        scan_system_fonts_async(function(sys_fonts, changed)
            if (not had_cache or changed) and mp.get_property("user-data/uosc/menu/type") == menu_type then
                local latest = is_ui
                    and (mp.get_property("osd-font") or DEFAULT_FONT)
                    or load_saved_danmaku_font()
                mp.commandv("script-message-to", "uosc", "update-menu",
                    utils.format_json(build_menu_props(mode, latest, sys_fonts)))
            end
        end)
    end
end

mp.register_script_message("open-ui-font", function(return_tab)
    open_font_menu("ui", "open-menu", return_tab)
end)

mp.register_script_message("open-danmaku-font", function(return_tab)
    open_font_menu("dm", "open-menu", return_tab)
end)

mp.register_script_message("set-ui-font", function(font, silent_flag)
    if not font or font == "" then return end
    mp.set_property("osd-font", font)
    save_ui_font(font)
    if silent_flag ~= "silent" then
        mp.osd_message("界面字体：" .. font, 1.8)
    end
end)

mp.register_script_message("set-danmaku-font", function(font, silent_flag)
    if not font or font == "" then return end
    current_dm_font = font
    mp.commandv("script-message", "dm-style-set", "fontname", font, "silent")
    if silent_flag ~= "silent" then
        mp.osd_message("弹幕字体：" .. font, 1.8)
    end
end)

-- Restore saved UI font on startup
local saved_ui = load_saved_ui_font()
if saved_ui then
    mp.set_property("osd-font", saved_ui)
end
