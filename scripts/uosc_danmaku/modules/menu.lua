local msg = require('mp.msg')
local utils = require("mp.utils")
local unpack = unpack or table.unpack

uosc_available = false
latest_menu_anime = nil

local search_seq = 0

local function get_open_uosc_menu_type()
    return mp.get_property_native("user-data/uosc/menu/type")
end

function update_menu_uosc(menu_type, menu_title, menu_item, menu_footnote, menu_cmd, query, use_update)
    local items = {}
    if type(menu_item) == "string" then
        table.insert(items, {
            title = menu_item,
            value = "",
            italic = true,
            keep_open = true,
            selectable = false,
            align = "center",
            icon = (menu_item:find("…", 1, true) ~= nil) and "spinner" or nil,
        })
    else
        items = menu_item
    end

    local menu_props = {
        type = menu_type,
        title = menu_title,
        search_style = menu_cmd and "palette" or "on_demand",
        search_debounce = menu_cmd and "submit" or 0,
        on_search = menu_cmd,
        footnote = menu_footnote,
        search_suggestion = query,
        items = items,
    }
    local json_props = utils.format_json(menu_props)
    local action = (use_update and get_open_uosc_menu_type() == menu_type) and "update-menu" or "open-menu"
    mp.commandv("script-message-to", "uosc", action, json_props)
    return json_props
end

-- 异步搜索番剧（不阻塞播放器 UI）
function get_animes(query)
    if not has_api_server() then
        show_message("未配置弹幕 API", 3.0)
        return
    end
    local encoded_query = url_encode(query)
    local full_url = options.api_server .. "/api/v2/search/anime?keyword=" .. encoded_query
    local menu_type = "menu_anime"
    local menu_title = "搜索弹幕"
    local menu_cmd = { "script-message-to", mp.get_script_name(), "search-anime-event" }

    search_seq = search_seq + 1
    local req_seq = search_seq

    if uosc_available then
        update_menu_uosc(menu_type, menu_title, "搜索中…", nil, menu_cmd, query, false)
    else
        show_message("搜索中…", 10)
    end
    msg.verbose("获取番剧列表：" .. full_url)

    local args = make_danmaku_request_args("GET", full_url)
    if not args then return end

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
        args = args,
    }, function(success, res)
        if req_seq ~= search_seq then return end
        local open_type = get_open_uosc_menu_type()
        if uosc_available and open_type ~= menu_type then return end

        if not success or not res or res.status ~= 0 then
            if uosc_available then
                update_menu_uosc(menu_type, menu_title, "请求失败", nil, menu_cmd, query, true)
            else
                show_message("请求失败", 3)
            end
            msg.error("HTTP 请求失败：" .. tostring(res and res.stderr or ""))
            return
        end

        local response = utils.parse_json(res.stdout or "")
        if not response or not response.animes or #response.animes == 0 then
            if uosc_available then
                update_menu_uosc(menu_type, menu_title, "无结果", nil, menu_cmd, query, true)
            else
                show_message("无结果", 3)
            end
            return
        end

        local items = {}
        for _, anime in ipairs(response.animes) do
            table.insert(items, {
                title = anime.animeTitle,
                hint = anime.typeDescription,
                value = {
                    "script-message-to",
                    mp.get_script_name(),
                    "search-episodes-event",
                    anime.animeTitle, anime.bangumiId,
                },
            })
        end

        if uosc_available then
            latest_menu_anime = update_menu_uosc(menu_type, menu_title, items, nil, menu_cmd, query, true)
        end
    end)
end

-- 异步加载剧集列表
function get_episodes(animeTitle, bangumiId)
    if not has_api_server() then
        show_message("未配置弹幕 API", 3.0)
        return
    end
    local url = options.api_server .. "/api/v2/bangumi/" .. bangumiId
    local menu_type = "menu_episodes"
    local menu_title = "选择剧集"

    search_seq = search_seq + 1
    local req_seq = search_seq

    if uosc_available then
        update_menu_uosc(menu_type, menu_title, "加载中…", nil, nil, nil, false)
    else
        show_message("加载中…", 10)
    end

    local args = make_danmaku_request_args("GET", url)
    if not args then return end

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
        args = args,
    }, function(success, res)
        if req_seq ~= search_seq then return end
        if uosc_available and get_open_uosc_menu_type() ~= menu_type then return end

        if not success or not res or res.status ~= 0 then
            if uosc_available then
                update_menu_uosc(menu_type, menu_title, "请求失败", nil, nil, nil, true)
            else
                show_message("请求失败", 3)
            end
            msg.error("HTTP 请求失败：" .. tostring(res and res.stderr or ""))
            return
        end

        local response = utils.parse_json(res.stdout or "")
        if not response or not response.bangumi or not response.bangumi.episodes then
            if uosc_available then
                update_menu_uosc(menu_type, menu_title, "无结果", nil, nil, nil, true)
            else
                show_message("无结果", 3)
            end
            return
        end

        local items = {}
        if latest_menu_anime then
            table.insert(items, {
                title = "返回搜索结果",
                icon = "arrow_back",
                value = { "script-message-to", mp.get_script_name(), "open-latest-menu-anime" },
                keep_open = false,
                selectable = true,
            })
        end

        for _, episode in ipairs(response.bangumi.episodes) do
            table.insert(items, {
                title = episode.episodeTitle,
                hint = episode.episodeNumber,
                value = {
                    "script-message-to", mp.get_script_name(), "load-danmaku",
                    animeTitle, episode.episodeTitle, episode.episodeId,
                },
                keep_open = false,
                selectable = true,
            })
        end

        if uosc_available then
            update_menu_uosc(menu_type, menu_title, items, mp.get_property("filename"), nil, nil, true)
        end
    end)
end

-- 打开弹幕搜索菜单
function open_input_menu()
    if not uosc_available then return end
    local items = {}
    if DANMAKU.anime and DANMAKU.episode then
        local episode = DANMAKU.episode:gsub("%s.-$", "")
        episode = episode:match("^(第.*[话回集]+)%s*") or episode
        items[#items + 1] = {
            title = string.format("%s · %s", DANMAKU.anime, episode),
            bold = true,
            keep_open = true,
            selectable = false,
            muted = true,
        }
    end

    local menu_props = {
        type = "menu_danmaku",
        title = "搜索弹幕",
        search_style = "palette",
        search_debounce = "submit",
        search_suggestion = parse_title(),
        on_search = { "script-message-to", mp.get_script_name(), "search-anime-event" },
        items = items,
    }
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json(menu_props))
end

-- 打开弹幕源添加管理菜单
function open_add_menu()
    if not uosc_available then return end
    local sources = {}
    for url, source in pairs(DANMAKU.sources) do
        if source.data then
            local item = { title = url, value = url, keep_open = true }
            if source.from == "api_server" then
                if source.blocked then
                    item.hint = "已屏蔽"
                    item.actions = { { icon = "check", name = "unblock", label = "解除屏蔽" } }
                else
                    item.hint = "弹幕库"
                    item.actions = { { icon = "not_interested", name = "block", label = "屏蔽" } }
                end
            else
                item.hint = "自定义"
                item.actions = { { icon = "delete", name = "delete", label = "删除" } }
            end
            table.insert(sources, item)
        end
    end
    local menu_props = {
        type = "menu_source",
        title = "添加弹幕源",
        search_style = "palette",
        search_debounce = "submit",
        on_search = { "script-message-to", mp.get_script_name(), "add-source-event" },
        items = sources,
        item_actions_place = "outside",
        callback = { mp.get_script_name(), 'setup-danmaku-source' },
    }
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json(menu_props))
end

-- 打开弹幕内容列表
function open_content_menu(pos)
    if not uosc_available then return end
    local items = {}
    local time_pos = pos or mp.get_property_native("time-pos")
    local duration = mp.get_property_number("duration", 0)

    if COMMENTS ~= nil then
        for _, event in ipairs(COMMENTS) do
            local text = event.clean_text:gsub("^m%s[mbl%s%-%d%.]+$", ""):gsub("^%s*(.-)%s*$", "%1")
            local delay = event.delay
            local start_time = event.start_time
            local end_time = event.end_time
            if text and text ~= "" and start_time >= 0 and start_time <= duration then
                local delay_num = delay and tonumber(delay)
                local adjust_label = "调整延迟"
                if delay_num and math.abs(delay_num) > 0 then
                    adjust_label = string.format("调整延迟 · %+.1fs", delay_num)
                end

                table.insert(items, {
                    title = abbr_str(text, 60),
                    hint = seconds_to_time(start_time),
                    actions = {
                        {
                            name = 'block_source',
                            icon = 'block',
                            label = '屏蔽来源',
                        },
                        {
                            name = 'adjust_delay',
                            icon = 'more_time',
                            label = adjust_label,
                        },
                    },
                    value = { "seek", start_time, "absolute" },
                    active = time_pos >= start_time and time_pos <= end_time,
                })
            end
        end
    end

    local menu_props = {
        type = "menu_content",
        title = "弹幕列表",
        items = items,
        item_actions_place = "outside",
        callback = { mp.get_script_name(), 'handle-danmaku-content-action' },
    }
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json(menu_props))
end

function open_style_menu()
    if type(open_danmaku_style_panel) == "function" then
        open_danmaku_style_panel()
    end
end

-- 打开以指定时间为起点的延迟输入菜单
function open_delay_from_time(source, time, status)
    if not uosc_available then return end
    local menu_props = {
        type = "menu_delay_from_time",
        title = status == "error" and "格式无效" or "弹幕延迟",
        search_style = "palette",
        search_debounce = "submit",
        footnote = "输入秒数或 1m30s",
        items = {},
        on_search = { "script-message-to", mp.get_script_name(), "setup-content-delay", tostring(time), tostring(source) },
    }
    if status == "error" then
        mp.add_timeout(1.0, function() open_delay_from_time(source, time) end)
    end
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json(menu_props))
end

-- 打开弹幕源延迟菜单
function open_delay_menu(source_url, status)
    if not uosc_available then return end
    local sources = {}
    for url, source in pairs(DANMAKU.sources) do
        if source.data and not source.blocked then
            local delay = 0
            if source.delay_segments then
                for _, seg in ipairs(source.delay_segments) do
                    if seg.start == 0 then
                        delay = seg.delay or 0
                        break
                    end
                end
            end
            table.insert(sources, {
                title = url,
                value = url,
                keep_open = true,
                hint = string.format("%+.1fs", delay + 1e-10),
                active = (url == source_url),
            })
        end
    end

    local menu_props = {
        type = "menu_delay",
        title = "弹幕延迟",
        search_style = "disabled",
        items = sources,
        callback = { mp.get_script_name(), 'setup-source-delay' },
    }
    if source_url ~= nil then
        if status == "error" then
            menu_props.title = "格式无效"
            mp.add_timeout(1.0, function() open_delay_menu(source_url) end)
        else
            menu_props.title = "输入延迟 · 秒或 1m30s"
        end
        menu_props.search_style = "palette"
        menu_props.search_debounce = "submit"
        menu_props.on_search = { "script-message-to", mp.get_script_name(), "setup-source-delay", source_url }
    end
    mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json(menu_props))
end

-- 弹幕 API 源连通性测试状态
local api_server_ui = {
    status = nil,
    message = nil,
    seq = 0,
}

function publish_danmaku_state()
    mp.set_property_native("user-data/porcelain/danmaku-state", {
        api_server = options.api_server or "",
        auto_load = options.auto_load == true,
        enabled = ENABLED == true,
        fontname = tostring(options.fontname or "Microsoft YaHei UI"),
        fontsize = tonumber(options.fontsize) or 36,
        opacity = tonumber(options.opacity) or 0.78,
        displayarea = tonumber(options.displayarea) or 0.72,
        scrolltime = tonumber(options.scrolltime) or 13,
        outline = tonumber(options.outline) or 1.0,
        shadow = tonumber(options.shadow) or 0.5,
        bold = options.bold == true,
        block_top = options.block_top == true,
        block_bottom = options.block_bottom == true,
        block_scroll = options.block_scroll == true,
        block_color = options.block_color == true,
        chConvert = tonumber(options.chConvert) or 0,
        api_test_status = api_server_ui.status,
        api_test_message = api_server_ui.message,
    })
end

local total_menu_items_config = {
    { title = "搜索弹幕",   icon = "search",    action = "open_search_danmaku_menu" },
    { title = "弹幕样式",   icon = "tune",      action = "open_danmaku_style_menu" },
    { title = "弹幕延迟",   icon = "more_time", action = "open_source_delay_menu" },
    { title = "添加弹幕源", icon = "add_box",   action = "open_add_source_menu" },
    { title = "弹幕列表",   icon = "list",      action = "open_content_danmaku_menu" },
}

local function has_active_playable_video()
    local path = mp.get_property("path")
    if not path or path == "" then return false end
    local video = mp.get_property_native("current-tracks/video")
    if not video or video["image"] or video["albumart"] then return false end
    local duration = mp.get_property_number("duration", 0)
    return duration == 0 or duration >= 60
end

local function test_api_server_connection(prefix_label, target_url, silent_toast)
    api_server_ui.seq = api_server_ui.seq + 1
    local seq = api_server_ui.seq
    local target = normalize_api_server_url(target_url ~= nil and target_url or options.api_server)
    if not target then
        api_server_ui.status = "error"
        api_server_ui.message = "未配置弹幕 API"
        publish_danmaku_state()
        if not silent_toast then
            show_message(api_server_ui.message, 2.5)
        end
        return
    end
    api_server_ui.status = "testing"
    api_server_ui.message = (prefix_label or "") .. "测试中…"
    publish_danmaku_state()

    local probe_url = target .. "/api/v2/search/anime?keyword=%E4%BD%A0%E7%9A%84%E5%90%8D%E5%AD%97"
    local base_args = make_danmaku_request_args("GET", probe_url)
    if not base_args then
        api_server_ui.status = "error"
        api_server_ui.message = "请求构建失败"
        publish_danmaku_state()
        return
    end
    local args = {}
    for i = 1, #base_args - 1 do
        table.insert(args, base_args[i])
    end
    table.insert(args, "-sS")
    table.insert(args, "--connect-timeout")
    table.insert(args, "8")
    table.insert(args, "--max-time")
    table.insert(args, "12")
    table.insert(args, "-w")
    table.insert(args, "\n__HTTP_CODE__:%{http_code}")
    table.insert(args, base_args[#base_args])

    local t0 = mp.get_time()
    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
        args = args,
    }, function(success, result, err)
        if seq ~= api_server_ui.seq then return end
        local elapsed_ms = math.floor((mp.get_time() - t0) * 1000 + 0.5)
        local stdout = (result and type(result.stdout) == "string") and result.stdout or ""
        local stderr = (result and type(result.stderr) == "string") and result.stderr or ""

        if not success or not result or result.status ~= 0 then
            local detail = stderr:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
            if detail == "" then detail = tostring(err or "请求失败") end
            if #detail > 60 then detail = detail:sub(1, 57) .. "…" end
            api_server_ui.status = "error"
            api_server_ui.message = "连接失败：" .. detail
            msg.warn("弹幕 API 源测试失败 (" .. target .. "): " .. detail)
        else
            local body, code_str = stdout:match("^(.*)\n__HTTP_CODE__:(%d+)%s*$")
            local http_code = tonumber(code_str) or 0
            body = body or stdout
            if http_code == 200 then
                local parsed = utils.parse_json(body)
                if type(parsed) == "table" and type(parsed.animes) == "table" then
                    api_server_ui.status = "ok"
                    api_server_ui.message = string.format("%s连接正常 · %d ms", prefix_label or "", elapsed_ms)
                else
                    api_server_ui.status = "error"
                    api_server_ui.message = "接口不兼容"
                end
            elseif http_code == 401 or http_code == 403 then
                api_server_ui.status = "error"
                api_server_ui.message = string.format("鉴权失败 HTTP %d", http_code)
            elseif http_code > 0 then
                api_server_ui.status = "error"
                api_server_ui.message = string.format("接口异常 HTTP %d", http_code)
            else
                api_server_ui.status = "error"
                api_server_ui.message = "无有效响应"
            end
        end

        publish_danmaku_state()
        if not silent_toast then
            show_message("弹幕 API：" .. tostring(api_server_ui.message), 3.0)
        end
    end)
end

local function apply_api_server_url(raw_url, reload_if_changed, silent_toast)
    local norm = normalize_api_server_url(raw_url)
    if not norm then
        api_server_ui.status = "error"
        api_server_ui.message = "地址格式无效"
        publish_danmaku_state()
        if not silent_toast then
            show_message(api_server_ui.message, 2.5)
        end
        return
    end

    local changed = not is_same_api_server(options.api_server, norm)
    options.api_server = norm
    save_api_server_config()
    publish_danmaku_state()

    test_api_server_connection(changed and "已保存 · " or "", norm, silent_toast)

    if changed and reload_if_changed ~= false and has_active_playable_video() and ENABLED then
        reload_danmaku_with_current_api(false)
    end
end

local function clear_api_server_url(silent_toast)
    api_server_ui.seq = api_server_ui.seq + 1
    options.api_server = ""
    api_server_ui.status = nil
    api_server_ui.message = nil
    save_api_server_config()
    publish_danmaku_state()
    if not silent_toast then
        show_message("已清空弹幕 API", 2.0)
    end
end

function open_add_total_menu(action)
    if not uosc_available then return end
    local is_update = (action == "update-menu")
    if not is_update and get_open_uosc_menu_type() == "menu_total" then
        mp.commandv("script-message-to", "uosc", "close-menu")
        return
    end
    local items = {}

    if DANMAKU.anime and DANMAKU.episode then
        local episode = DANMAKU.episode:gsub("%s.-$", "")
        episode = episode:match("^(第.*[话回集]+)%s*") or episode
        items[#items + 1] = {
            title = string.format("%s · %s", DANMAKU.anime, episode),
            keep_open = true,
            selectable = false,
            muted = true,
            separator = true,
        }
    end

    for idx, config in ipairs(total_menu_items_config) do
        table.insert(items, {
            title = config.title,
            icon = config.icon,
            separator = (idx == #total_menu_items_config),
            value = { "script-message-to", mp.get_script_name(), config.action },
            keep_open = false,
            selectable = true,
        })
    end

    table.insert(items, {
        title = "弹幕设置…",
        hint = (not has_api_server()) and "未配 API" or nil,
        icon = "settings",
        value = { "script-message-to", "settings_center", "open", "danmaku" },
        keep_open = false,
        selectable = true,
    })

    local menu_props = {
        type = "menu_total",
        title = "弹幕",
        search_style = "disabled",
        items = items,
    }
    mp.commandv("script-message-to", "uosc", action or "open-menu", utils.format_json(menu_props))
end

local function register_danmaku_uosc_buttons()
    mp.commandv(
        "script-message-to",
        "uosc",
        "set-button",
        "danmaku_menu",
        utils.format_json({
            icon = "tune",
            tooltip = "弹幕",
            command = "script-message open_add_total_menu",
        })
    )

    local vis = (type(get_danmaku_visibility) == "function" and get_danmaku_visibility())
    mp.commandv("script-message-to", "uosc", "set", "show_danmaku", vis and "on" or "off")
end

register_danmaku_uosc_buttons()
mp.add_timeout(0.5, register_danmaku_uosc_buttons)

mp.register_script_message('uosc-version', function()
    uosc_available = true
    register_danmaku_uosc_buttons()
end)

mp.register_script_message("set", function(prop, value)
    if prop ~= "show_danmaku" then return end
    if value == "on" then
        ENABLED = true
        if COMMENTS == nil then
            set_danmaku_visibility(true)
            local path = mp.get_property("path")
            init(path)
        else
            show_loaded()
            show_danmaku_func()
        end
    else
        show_message("关闭弹幕", 2)
        ENABLED = false
        hide_danmaku_func()
    end
    mp.commandv("script-message-to", "uosc", "set", "show_danmaku", value)
end)

mp.register_script_message("search-anime-event", function(query)
    if uosc_available then
        mp.commandv("script-message-to", "uosc", "close-menu", "menu_danmaku")
    end
    get_animes(query)
end)

mp.register_script_message("search-episodes-event", function(animeTitle, bangumiId)
    if uosc_available then
        mp.commandv("script-message-to", "uosc", "close-menu", "menu_anime")
    end
    get_episodes(animeTitle, bangumiId)
end)

mp.register_script_message("load-danmaku", function(animeTitle, episodeTitle, episodeId)
    ENABLED = true
    DANMAKU.anime = animeTitle
    DANMAKU.episode = episodeTitle
    set_episode_id(episodeId, true)
end)

mp.register_script_message("add-source-event", function(query)
    if uosc_available then
        mp.commandv("script-message-to", "uosc", "close-menu", "menu_source")
    end
    ENABLED = true
    add_danmaku_source(query, true)
end)

mp.register_script_message("open_danmaku_style_menu", function()
    if uosc_available then
        mp.commandv("script-message-to", "uosc", "close-menu", "menu_total")
    end
    open_style_menu()
end)

mp.register_script_message("open_content_danmaku_menu", function()
    if uosc_available then
        mp.commandv("script-message-to", "uosc", "close-menu", "menu_total")
    end
    open_content_menu()
end)

mp.register_script_message("open-latest-menu-anime", function()
    if uosc_available and latest_menu_anime then
        mp.commandv("script-message-to", "uosc", "open-menu", latest_menu_anime)
    end
end)

local REBUILD_STYLE_KEYS = {
    fontsize = true,
    scrolltime = true,
    fixtime = true,
    max_screen_danmaku = true,
    merge_tolerance = true,
    chConvert = true,
}

local function apply_danmaku_style_change(need_rebuild, toast)
    if type(save_danmaku_style) == "function" then
        save_danmaku_style()
    end
    if ENABLED and COMMENTS ~= nil then
        if need_rebuild and type(convert_danmaku_to_ass_events) == "function" then
            convert_danmaku_to_ass_events(true)
        end
        if type(render) == "function" then
            render()
        end
    end
    publish_danmaku_state()
    if toast then
        mp.osd_message(toast, 1.8)
    end
end

mp.register_script_message("dm-style-set", function(key, val)
    if not key then return end
    if key == "fontname" then
        options[key] = tostring(val)
    elseif key == "bold" or key == "block_top" or key == "block_bottom" or key == "block_scroll" or key == "block_color" then
        options[key] = (val == "true" or val == "yes" or val == "1")
    else
        local num = tonumber(val)
        if not num then return end
        options[key] = num
    end
    apply_danmaku_style_change(REBUILD_STYLE_KEYS[key] == true, nil)
end)

mp.register_script_message("dm-style-toggle", function(key)
    if not key then return end
    options[key] = not (options[key] == true)
    apply_danmaku_style_change(false, nil)
end)

mp.register_script_message("dm-style-preset", function(preset_id, mode)
    local p = find_danmaku_preset(preset_id)
    if not p then return end
    for _, k in ipairs(DANMAKU_PRESET_STYLE_KEYS) do
        if p.values and p.values[k] ~= nil then
            options[k] = p.values[k]
        end
    end
    DANMAKU_ACTIVE_PRESET_ID = p.id
    local silent = (mode == "silent")
    apply_danmaku_style_change(true, silent and nil or ("弹幕样式：" .. p.title))
end)

mp.register_script_message("dm-style-reset", function(mode)
    if type(DANMAKU_STYLE_DEFAULTS) == "table" then
        for _, k in ipairs(DANMAKU_PRESET_STYLE_KEYS) do
            if DANMAKU_STYLE_DEFAULTS[k] ~= nil then
                options[k] = DANMAKU_STYLE_DEFAULTS[k]
            end
        end
    end
    local silent = (mode == "silent")
    apply_danmaku_style_change(true, silent and nil or "已恢复默认样式")
end)

mp.register_script_message('setup-danmaku-source', function(json)
    local event = utils.parse_json(json)
    if event and event.type == 'activate' then
        if event.action == "delete" then
            DANMAKU.sources[event.value] = nil
            remove_source_from_history(event.value)
            mp.commandv("script-message-to", "uosc", "close-menu", "menu_source")
            open_add_menu()
            load_danmaku(true)
        elseif event.action == "block" then
            DANMAKU.sources[event.value]["blocked"] = true
            add_source_to_history(event.value, DANMAKU.sources[event.value])
            mp.commandv("script-message-to", "uosc", "close-menu", "menu_source")
            open_add_menu()
            load_danmaku(true)
        elseif event.action == "unblock" then
            DANMAKU.sources[event.value]["blocked"] = false
            add_source_to_history(event.value, DANMAKU.sources[event.value])
            mp.commandv("script-message-to", "uosc", "close-menu", "menu_source")
            open_add_menu()
            load_danmaku(true)
        end
    end
end)

mp.register_script_message("setup-source-delay", function(query, text)
    local event = utils.parse_json(query)
    if event ~= nil then
        if event.type == "activate" then
            open_delay_menu(event.value)
        end
    else
        if text == nil or text == "" then return end
        local delay = parse_delay_input(text)
        if delay ~= nil then
            mp.commandv("script-message", "danmaku-delay", tostring(delay), "0")
            mp.commandv("script-message-to", "uosc", "close-menu", "menu_delay")
            mp.add_timeout(0.1, function()
                open_delay_menu(query, "refresh")
            end)
        else
            open_delay_menu(query, "error")
        end
    end
end)

mp.register_script_message('handle-danmaku-content-action', function(json)
    local event = utils.parse_json(json)
    if not event or event.type ~= 'activate' then return end

    if event.action then
        local d = COMMENTS[event.index]
        if not d or not d.source then return end
        if event.action == "block_source" then
            DANMAKU.sources[d.source]["blocked"] = true
            add_source_to_history(d.source, DANMAKU.sources[d.source])
            mp.commandv("script-message-to", "uosc", "close-menu", "menu_content")
            load_danmaku(true)
        elseif event.action == "adjust_delay" then
            mp.commandv("script-message", "open_content_delay_menu", d.source, tostring(d.start_time))
        end
    elseif event.value then
        if type(event.value) == "table" then
            mp.commandv(unpack(event.value))
        else
            mp.command(event.value)
        end
        mp.commandv("script-message-to", "uosc", "close-menu", "menu_content")
    end
end)

mp.register_script_message("set-api-server-url", function(raw_url, silent_flag)
    local trimmed = tostring(raw_url or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local silent = (silent_flag == "silent")
    if trimmed == "" then
        clear_api_server_url(silent)
        return
    end
    apply_api_server_url(trimmed, true, silent)
end)

mp.register_script_message("clear-api-server", function(silent_flag)
    clear_api_server_url(silent_flag == "silent")
end)

mp.register_script_message("test-api-server", function(silent_flag)
    test_api_server_connection("", options.api_server, silent_flag == "silent")
end)

mp.register_script_message("set-auto-load", function(val)
    options.auto_load = (val == "true" or val == "yes" or val == "1")
    publish_danmaku_state()
end)

mp.add_timeout(0.2, publish_danmaku_state)

mp.register_script_message("open_content_delay_menu", function(source, time)
    open_delay_from_time(source, tonumber(time))
end)

mp.register_script_message("setup-content-delay", function(...)
    local args = { ... }
    if #args >= 2 then
        local time = tonumber(args[1])
        local source = args[2]
        local delay_str = args[3]
        local delay = parse_delay_input(delay_str)
        if delay ~= nil then
            mp.commandv("script-message", "danmaku-delay", tostring(delay), tostring(time), tostring(source))
            mp.commandv("script-message-to", "uosc", "close-menu", "menu_delay_from_time")
        else
            open_delay_from_time(source, tonumber(time), "error")
        end
    end
end)
