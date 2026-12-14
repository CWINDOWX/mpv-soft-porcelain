--[[
    柔雾瓷白 · 居中双栏设置中心（原生 ASS 交互面板）
    - 入口：底栏齿轮按钮（button:settings）与快捷键 Ctrl+,
    - 6 分类导航：外观 / 播放与画质 / 弹幕 / 跳过 OP/ED / Bangumi / 工具与关于
    - 持久化：~~/saved-player-prefs.json
]]

local mp = require("mp")
local utils = require("mp.utils")
local assdraw = require("mp.assdraw")
local win_proxy = dofile(mp.command_native({"expand-path", "~~/script-modules/win_proxy.lua"}))

local APP_VERSION = "v0.3.0"
local REPO_OWNER = "CWINDOWX"
local REPO_NAME = "mpv-soft-porcelain"
local REPO_BRANCH = "feat/soft-ui-danmaku-suite"
local REPO_HTML_URL = "https://github.com/" .. REPO_OWNER .. "/" .. REPO_NAME
local DEFAULT_BGM_API = "https://api.bgm.tv"
local DEFAULT_FONT = "Microsoft YaHei UI"

local CFG_DIR = mp.command_native({"expand-path", "~~/"})
local PREFS_PATH = mp.command_native({"expand-path", "~~/saved-player-prefs.json"})

-- ===================== Theme Palette (ASS BGR hex) =====================
local T = {
    id = "porcelain",
    is_dark = false,
    bg = "FAF6F4",
    surface = "FFFFFF",
    surface_hover = "F8F1EA",
    fg = "B87835",
    fg_hover = "A06428",
    fg_soft = "F3E6DA",
    fgt = "FFFFFF",
    bgt = "3B291E",
    muted = "8B7464",
    track = "E1D5CB",
    curtain = "F0E8E2",
    success = "6F9D2A",
    error = "5D45D6",
    error_hover = "4A33BD",
    shadow = "000000",
    shadow_mult = 1.0,
}

local FALLBACK_THEME_CARDS = {
    { id = "porcelain", name = "柔雾瓷白", is_dark = false, bg = "FAF6F4", surface = "FFFFFF", fg = "B87835", bgt = "3B291E" },
    { id = "sakura",    name = "樱雾浅粉", is_dark = false, bg = "F6F4FB", surface = "FFFFFF", fg = "7C5AC8", bgt = "251E2E" },
    { id = "celadon",   name = "青瓷抹茶", is_dark = false, bg = "F4F7F2", surface = "FFFFFF", fg = "6E8B2E", bgt = "262D1B" },
    { id = "amber",     name = "暖纸琥珀", is_dark = false, bg = "EFF6FA", surface = "F9FDFF", fg = "2A76C2", bgt = "1C242D" },
    { id = "midnight",  name = "暮夜深蓝", is_dark = true,  bg = "2B1E16", surface = "3E2C21", fg = "E8A86C", bgt = "F6EDE6" },
    { id = "obsidian",  name = "极夜墨黑", is_dark = true,  bg = "17110E", surface = "291F19", fg = "F2B87E", bgt = "F8F2ED" },
}

local FALLBACK_SHADER_PRESETS = {
    { id = "none",        title = "原画" },
    { id = "a4k_fast",    title = "Anime4K 轻量" },
    { id = "a4k_hq",      title = "Anime4K 高清" },
    { id = "a4k_restore", title = "老番修复" },
}

local TABS = {
    { id = "appearance", icon = "palette",      title = "外观" },
    { id = "playback",   icon = "high_quality", title = "播放与画质" },
    { id = "danmaku",    icon = "subtitles",    title = "弹幕" },
    { id = "skip",       icon = "skip_next",    title = "跳过 OP/ED" },
    { id = "bangumi",    icon = "bookmark",     title = "Bangumi" },
    { id = "about",      icon = "info",         title = "工具与关于" },
}

local TAB_BY_ID = {}
for _, tab in ipairs(TABS) do
    TAB_BY_ID[tab.id] = tab
end

-- ===================== Persisted Player Prefs =====================
local prefs = {
    last_tab = "appearance",
    ontop = nil,
    hwdec = nil,
    audio_device = nil,
    save_position_on_quit = nil,
    keep_open = nil,
    danmaku_auto_load = nil,
}

local function load_prefs()
    local f = io.open(PREFS_PATH, "rb")
    if not f then return end
    local raw = f:read("*a")
    f:close()
    local parsed = raw and utils.parse_json(raw)
    if type(parsed) ~= "table" then return end
    if type(parsed.last_tab) == "string" and TAB_BY_ID[parsed.last_tab] then
        prefs.last_tab = parsed.last_tab
    end
    if type(parsed.ontop) == "boolean" then prefs.ontop = parsed.ontop end
    if type(parsed.hwdec) == "string" and parsed.hwdec ~= "" then prefs.hwdec = parsed.hwdec end
    if type(parsed.audio_device) == "string" and parsed.audio_device ~= "" then prefs.audio_device = parsed.audio_device end
    if type(parsed.save_position_on_quit) == "boolean" then prefs.save_position_on_quit = parsed.save_position_on_quit end
    if type(parsed.keep_open) == "boolean" then prefs.keep_open = parsed.keep_open end
    if type(parsed.danmaku_auto_load) == "boolean" then prefs.danmaku_auto_load = parsed.danmaku_auto_load end
end

local function save_prefs()
    local payload = utils.format_json(prefs)
    if not payload then return end
    local tmp = PREFS_PATH .. ".tmp"
    local f = io.open(tmp, "wb")
    if f then
        f:write(payload)
        f:close()
        os.remove(PREFS_PATH)
        if os.rename(tmp, PREFS_PATH) then return end
    end
    local f2 = io.open(PREFS_PATH, "wb")
    if f2 then
        f2:write(payload)
        f2:close()
    end
end

local function apply_persisted_mpv_prefs()
    if type(prefs.ontop) == "boolean" then mp.set_property_bool("ontop", prefs.ontop) end
    if type(prefs.hwdec) == "string" then mp.set_property("hwdec", prefs.hwdec) end
    if type(prefs.audio_device) == "string" then mp.set_property("audio-device", prefs.audio_device) end
    if type(prefs.save_position_on_quit) == "boolean" then mp.set_property_bool("save-position-on-quit", prefs.save_position_on_quit) end
    if type(prefs.keep_open) == "boolean" then mp.set_property("keep-open", prefs.keep_open and "yes" or "no") end
end

-- ===================== Live Observed State =====================
local S = {
    themes = FALLBACK_THEME_CARDS,
    shader = { preset = "a4k_hq", deband = false, memc = false, presets = FALLBACK_SHADER_PRESETS },
    skip = {
        mode = "prompt",
        skip_op = true,
        skip_ed = true,
        skip_preview = false,
        ed_next_episode = false,
        custom_op_names = "",
        custom_ed_names = "",
    },
    danmaku = {
        api_server = "",
        auto_load = true,
        enabled = true,
        fontname = DEFAULT_FONT,
        fontsize = 36,
        opacity = 0.78,
        displayarea = 0.72,
        scrolltime = 13,
        api_test_status = nil,
        api_test_message = nil,
    },
    bangumi = {
        logged_in = false,
        nickname = "",
        username = "",
        mode = "prompt",
        prompt_timeout = 5,
        remaining_sec = 90,
        api_base = DEFAULT_BGM_API,
        is_official = true,
        mirror_status = nil,
        mirror_message = nil,
        login_status = nil,
        login_error = nil,
    },
    audio_devices = {},
    audio_device = "auto",
    hwdec = "auto-copy",
    ontop = false,
    save_position_on_quit = true,
    keep_open = true,
    local_commit = nil,
    git_checked = false,
    update_status = nil,
    update_message = nil,
    update_detail = nil,
    update_url = nil,
    update_seq = 0,
}

-- ===================== Overlay & Interaction State =====================
local overlay = mp.create_osd_overlay("ass-events")
overlay.z = 2300

local P = {
    open = false,
    opacity = 0,
    osd_w = 1280,
    osd_h = 720,
    margin_top = 0,
    margin_left = 0,
    margin_right = 0,
    margin_bottom = 0,
    ui_font = mp.get_property("osd-font") or DEFAULT_FONT,
    tab = "appearance",
    scroll_y = 0,
    max_scroll = 0,
    scroll_by_tab = {},
    mx = -1,
    my = -1,
    hover_id = nil,
    modal_rect = nil,
    body_rect = nil,
    hitboxes = {},
    fade_timer = nil,
    keys_bound = false,
    prev_menu_type = nil,
    awaiting_sub_return = nil,
}

-- ===================== Helpers =====================
local function clamp(lo, v, hi)
    return math.max(lo, math.min(hi, v))
end

local function round(v)
    return math.floor(v + 0.5)
end

local function alpha_hex(opacity)
    local a = 255 - round(clamp(0, opacity, 1) * 255)
    return string.format("%02X", a)
end

local function ass_escape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\")
    s = s:gsub("{", "\\{")
    s = s:gsub("}", "\\}")
    s = s:gsub("[\r\n]+", " ")
    return s
end

local function estimate_em(s)
    local em = 0
    for ch in tostring(s or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if #ch >= 3 then
            em = em + 1.0
        elseif ch == " " then
            em = em + 0.32
        elseif ch:match("[A-Z]") then
            em = em + 0.64
        else
            em = em + 0.54
        end
    end
    return em
end

local function truncate_px(s, max_px, font_size)
    s = tostring(s or "")
    if max_px <= 0 or font_size <= 0 then return "" end
    local max_em = max_px / font_size
    if estimate_em(s) <= max_em then return s end
    local out, em = {}, 0
    local limit = math.max(1.5, max_em - 1.0)
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local w = (#ch >= 3) and 1.0 or (ch == " " and 0.32 or (ch:match("[A-Z]") and 0.64 or 0.54))
        if em + w > limit then
            return table.concat(out) .. "…"
        end
        em = em + w
        out[#out + 1] = ch
    end
    return s
end

local function pt_in(x, y, r)
    return r and x >= r.ax and x <= r.bx and y >= r.ay and y <= r.by
end

local function draw_rrect(ass, ax, ay, bx, by, r, color, opacity, border, border_color, border_op, clip)
    ass:new_event()
    local tags = string.format("\\pos(0,0)\\rDefault\\an7\\blur0\\bord%s\\1c&H%s&\\1a&H%s&",
        tostring(border or 0), color, alpha_hex(opacity))
    if border and border > 0 then
        tags = tags .. string.format("\\3c&H%s&\\3a&H%s&", border_color or T.track, alpha_hex(border_op or opacity))
    end
    if clip then tags = tags .. clip end
    ass:append("{" .. tags .. "}")
    ass:draw_start()
    if r and r > 0 then
        ass:round_rect_cw(ax, ay, bx, by, r)
    else
        ass:rect_cw(ax, ay, bx, by)
    end
    ass:draw_stop()
end

local function draw_txt(ass, x, y, align, text, size, color, opacity, bold, font, clip)
    ass:new_event()
    local fn = font or P.ui_font
    local tags = string.format("\\pos(%.1f,%.1f)\\rDefault\\an%d\\blur0\\bord0\\shad0\\fn%s\\fs%d\\1c&H%s&\\alpha&H%s&%s",
        x, y, align, fn, size, color, alpha_hex(opacity), bold and "\\b1" or "")
    if clip then tags = tags .. clip end
    ass:append("{" .. tags .. "}" .. text)
end

local function add_hitbox(id, rect, on_click, in_body)
    P.hitboxes[#P.hitboxes + 1] = {
        id = id,
        rect = rect,
        on_click = on_click,
        in_body = in_body == true,
    }
end

local function find_hitbox(x, y)
    for i = #P.hitboxes, 1, -1 do
        local hb = P.hitboxes[i]
        if (not hb.in_body or pt_in(x, y, P.body_rect)) and pt_in(x, y, hb.rect) then
            return hb
        end
    end
    return nil
end

-- ===================== Version Check (GitHub Releases + Branch Fallback) =====================
local function parse_semver(raw)
    local cleaned = tostring(raw or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^[vV]", "")
    local core, suffix = cleaned:match("^(%d+[%.%d]*)(.*)$")
    if not core then return nil end
    local nums = {}
    for n in core:gmatch("%d+") do
        nums[#nums + 1] = tonumber(n) or 0
    end
    if #nums == 0 then return nil end
    suffix = (suffix or ""):gsub("^[%-%._]+", ""):lower()
    return { nums = nums, suffix = suffix }
end

local function is_newer_version(remote_tag, current_ver)
    local r = parse_semver(remote_tag)
    local c = parse_semver(current_ver)
    if r and c then
        local max_len = math.max(#r.nums, #c.nums)
        for i = 1, max_len do
            local rv = r.nums[i] or 0
            local cv = c.nums[i] or 0
            if rv ~= cv then return rv > cv end
        end
        if r.suffix == "" and c.suffix ~= "" then return true end
        if r.suffix ~= "" and c.suffix == "" then return false end
        return r.suffix > c.suffix
    end
    local nr = tostring(remote_tag or ""):gsub("^[vV]", "")
    local nc = tostring(current_ver or ""):gsub("^[vV]", "")
    return nr ~= "" and nr ~= nc
end

local render_panel -- forward declaration

local function github_get_json(url, cb)
    local args = {
        "curl", "-sS", "-L", "--compressed",
        "--connect-timeout", "8", "--max-time", "14",
        "-H", "Accept: application/vnd.github+json",
        "-H", "X-GitHub-Api-Version: 2022-11-28",
        "-H", "User-Agent: PorcelainMPV-PC/" .. APP_VERSION,
    }
    local pxy = win_proxy.resolve(url)
    if pxy then
        table.insert(args, "-x")
        table.insert(args, pxy)
    end
    table.insert(args, "-w")
    table.insert(args, "\n__HTTP_CODE__:%{http_code}")
    table.insert(args, url)

    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
        args = args,
    }, function(success, res, err)
        if not success or not res or res.status ~= 0 then
            local detail = (res and type(res.stderr) == "string") and res.stderr or tostring(err or "请求失败")
            detail = detail:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
            if #detail > 68 then detail = detail:sub(1, 65) .. "…" end
            cb(0, nil, detail ~= "" and detail or "无法连接 GitHub")
            return
        end
        local stdout = type(res.stdout) == "string" and res.stdout or ""
        local body, code_str = stdout:match("^(.*)\n__HTTP_CODE__:(%d+)%s*$")
        local code = tonumber(code_str) or 0
        body = body or stdout
        local parsed = (code >= 200 and code < 300) and utils.parse_json(body) or nil
        cb(code, parsed, nil)
    end)
end

local function ensure_local_git_commit()
    if S.git_checked then return end
    S.git_checked = true
    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
        args = { "git", "-C", CFG_DIR, "rev-parse", "--short", "HEAD" },
    }, function(ok, res)
        if ok and res and res.status == 0 and type(res.stdout) == "string" then
            local sha = res.stdout:gsub("%s+", "")
            if sha ~= "" then
                S.local_commit = sha
                if P.open and P.tab == "about" then render_panel() end
            end
        end
    end)
end

local function check_branch_commits_fallback(seq)
    local commit_url = string.format(
        "https://api.github.com/repos/%s/%s/commits/%s",
        REPO_OWNER, REPO_NAME, REPO_BRANCH
    )
    github_get_json(commit_url, function(code, data, err)
        if seq ~= S.update_seq then return end
        if err then
            S.update_status = "error"
            S.update_message = "检查失败：" .. err
            S.update_detail = nil
            if P.open then render_panel() end
            return
        end
        if code == 403 then
            S.update_status = "error"
            S.update_message = "GitHub 请求频率受限"
            S.update_detail = nil
            if P.open then render_panel() end
            return
        end
        if code ~= 200 or type(data) ~= "table" or type(data.sha) ~= "string" then
            S.update_status = "ok"
            S.update_message = "已是最新 · " .. APP_VERSION
            S.update_detail = nil
            S.update_url = REPO_HTML_URL
            if P.open then render_panel() end
            return
        end

        local remote_full = data.sha
        local remote_short = remote_full:sub(1, 7)
        local commit_msg = (type(data.commit) == "table" and type(data.commit.message) == "string")
            and data.commit.message:match("^([^\r\n]+)") or ""
        local commit_date = (type(data.commit) == "table" and type(data.commit.committer) == "table"
            and type(data.commit.committer.date) == "string")
            and data.commit.committer.date:sub(1, 10) or ""
        local html_url = (type(data.html_url) == "string" and data.html_url ~= "") and data.html_url or REPO_HTML_URL

        if S.local_commit and S.local_commit:lower() == remote_short:lower() then
            S.update_status = "ok"
            S.update_message = string.format("已是最新 · %s · %s", APP_VERSION, remote_short)
            S.update_detail = commit_date ~= "" and commit_date or nil
            S.update_url = REPO_HTML_URL
            if P.open then render_panel() end
            return
        end

        if S.local_commit then
            mp.command_native_async({
                name = "subprocess",
                playback_only = false,
                capture_stdout = true,
                capture_stderr = true,
                args = { "git", "-C", CFG_DIR, "merge-base", "--is-ancestor", remote_full, "HEAD" },
            }, function(ok2, res2)
                if seq ~= S.update_seq then return end
                if ok2 and res2 and res2.status == 0 then
                    S.update_status = "ok"
                    S.update_message = string.format("已是最新 · %s · %s", APP_VERSION, S.local_commit)
                    S.update_detail = nil
                    S.update_url = REPO_HTML_URL
                else
                    S.update_status = "update"
                    S.update_message = commit_date ~= ""
                        and string.format("新提交 %s · %s", remote_short, commit_date)
                        or ("新提交 " .. remote_short)
                    S.update_detail = commit_msg
                    S.update_url = html_url
                end
                if P.open then render_panel() end
            end)
        else
            S.update_status = "update"
            S.update_message = commit_date ~= ""
                and string.format("最新提交 %s · %s", remote_short, commit_date)
                or ("最新提交 " .. remote_short)
            S.update_detail = commit_msg
            S.update_url = html_url
            if P.open then render_panel() end
        end
    end)
end

local function handle_release_obj(seq, rel)
    local tag = type(rel.tag_name) == "string" and rel.tag_name or ""
    if tag == "" then
        check_branch_commits_fallback(seq)
        return
    end
    local pub = type(rel.published_at) == "string" and rel.published_at:sub(1, 10) or ""
    local html_url = (type(rel.html_url) == "string" and rel.html_url ~= "")
        and rel.html_url or (REPO_HTML_URL .. "/releases/tag/" .. tag)
    local title = (type(rel.name) == "string" and rel.name ~= "") and rel.name or tag

    if is_newer_version(tag, APP_VERSION) then
        S.update_status = "update"
        S.update_message = pub ~= "" and string.format("新版本 %s · %s", tag, pub) or ("新版本 " .. tag)
        S.update_detail = title ~= tag and title or nil
        S.update_url = html_url
    else
        S.update_status = "ok"
        S.update_message = "已是最新 · " .. tag
        S.update_detail = pub ~= "" and pub or nil
        S.update_url = html_url
    end
    if P.open then render_panel() end
end

local function check_for_updates()
    if S.update_status == "checking" then return end
    ensure_local_git_commit()
    S.update_seq = S.update_seq + 1
    local seq = S.update_seq
    S.update_status = "checking"
    S.update_message = "检查中…"
    S.update_detail = nil
    if P.open then render_panel() end

    local list_url = string.format("https://api.github.com/repos/%s/%s/releases?per_page=1", REPO_OWNER, REPO_NAME)
    github_get_json(list_url, function(code, data, err)
        if seq ~= S.update_seq then return end
        if err then
            S.update_status = "error"
            S.update_message = "检查失败：" .. err
            if P.open then render_panel() end
            return
        end
        if code == 403 then
            S.update_status = "error"
            S.update_message = "GitHub 请求频率受限"
            if P.open then render_panel() end
            return
        end
        if code == 200 and type(data) == "table" and type(data[1]) == "table" and data[1].tag_name then
            handle_release_obj(seq, data[1])
            return
        end
        if code == 200 or code == 404 then
            check_branch_commits_fallback(seq)
            return
        end
        S.update_status = "error"
        S.update_message = string.format("检查失败 HTTP %d", code)
        if P.open then render_panel() end
    end)
end

local function open_url_external(url)
    if not url or url == "" then return end
    mp.command_native_async({
        name = "subprocess",
        playback_only = false,
        args = { "cmd", "/c", "start", "", url },
    })
end

-- ===================== Audio Device List Filter =====================
local function get_clean_audio_devices()
    local raw = S.audio_devices or {}
    local out = {}
    local cur = S.audio_device or "auto"
    local has_cur = false

    for _, dev in ipairs(raw) do
        if type(dev) == "table" and type(dev.name) == "string" then
            local name = dev.name
            local desc = tostring(dev.description or name)
            local is_cur = (name == cur)
            if name == "auto" then
                table.insert(out, 1, { id = "auto", label = "系统默认" })
                if is_cur then has_cur = true end
            elseif name:match("^wasapi/") or is_cur then
                local short = desc:gsub("%s*%([^%)]*WASAPI[^%)]*%)", ""):gsub("^%s+", ""):gsub("%s+$", "")
                if short == "" then short = name end
                table.insert(out, { id = name, label = short })
                if is_cur then has_cur = true end
            end
        end
    end
    if #out == 0 then
        table.insert(out, { id = "auto", label = "系统默认" })
    end
    if not has_cur and cur ~= "" and cur ~= "auto" then
        table.insert(out, { id = cur, label = cur })
    end
    while #out > 7 do
        if out[#out].id == cur then
            table.remove(out, #out - 1)
        else
            table.remove(out)
        end
    end
    return out
end

-- ===================== Panel Control & Sub-menu Handoff =====================
local close_panel -- forward
local open_panel  -- forward

local function update_uosc_button()
    mp.commandv("script-message-to", "uosc", "set-button", "settings", utils.format_json({
        icon = "settings",
        active = P.open,
        tooltip = "设置",
        command = "script-message-to settings_center toggle",
    }))
end

local function open_url_input(kind)
    local is_dm = (kind == "danmaku")
    local return_tab = is_dm and "danmaku" or "bangumi"
    local cur_url = is_dm and (S.danmaku.api_server or "") or (S.bangumi.api_base or DEFAULT_BGM_API)
    P.awaiting_sub_return = return_tab
    close_panel(true, true)

    local menu = {
        type = "settings_url_input_" .. kind,
        title = is_dm and "弹幕 API" or "Bangumi API",
        footnote = "Enter 保存 · Esc 返回",
        search_style = "palette",
        search_debounce = "submit",
        search_suggestion = cur_url,
        on_search = { "script-message-to", "settings_center", "submit-url", kind },
        on_close = { "script-message-to", "settings_center", "return-from-sub", return_tab },
        items = {},
    }
    mp.add_timeout(0.03, function()
        mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json(menu))
    end)
end

local function open_skip_name_input(kind)
    local is_op = (kind == "op")
    local cur_val = is_op and (S.skip.custom_op_names or "") or (S.skip.custom_ed_names or "")
    P.awaiting_sub_return = "skip"
    close_panel(true, true)

    local menu = {
        type = "settings_skip_names_" .. kind,
        title = is_op and "片头章节名" or "片尾章节名",
        footnote = "逗号分隔 · Enter 保存 · Esc 返回",
        search_style = "palette",
        search_debounce = "submit",
        search_suggestion = cur_val,
        on_search = { "script-message-to", "settings_center", "submit-skip-names", kind },
        on_close = { "script-message-to", "settings_center", "return-from-sub", "skip" },
        items = {},
    }
    mp.add_timeout(0.03, function()
        mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json(menu))
    end)
end

local function open_font_picker_sub(mode)
    local return_tab = (mode == "ui") and "appearance" or "danmaku"
    P.awaiting_sub_return = return_tab
    close_panel(true, true)
    mp.add_timeout(0.03, function()
        mp.commandv("script-message-to", "font_picker",
            mode == "ui" and "open-ui-font" or "open-danmaku-font",
            return_tab)
    end)
end

-- ===================== Reusable Body Drawing Primitives =====================
local function draw_body_widgets(ass, content_ax, content_bx, body_ay, body_by, scale, op)
    local pad_x = round(18 * scale)
    local inner_ax = content_ax + pad_x
    local inner_bx = content_bx - pad_x - round(6 * scale)
    local inner_w = inner_bx - inner_ax
    local clip = string.format("\\clip(%d,%d,%d,%d)", content_ax, body_ay, content_bx, body_by)
    local y = body_ay + round(14 * scale) - P.scroll_y
    local start_y = y

    local function section_header(text)
        draw_txt(ass, inner_ax + round(2 * scale), y + round(7 * scale), 4,
            ass_escape(text), math.max(11, round(11.5 * scale)), T.muted, op * 0.92, true, nil, clip)
        y = y + round(20 * scale)
    end

    local function draw_card_bg(cy, ch)
        draw_rrect(ass, inner_ax, cy, inner_bx, cy + ch, round(10 * scale),
            T.surface, op * 0.96, 1, T.track, op * (T.is_dark and 0.55 or 0.42), clip)
    end

    local function draw_divider(dy)
        draw_rrect(ass, inner_ax + round(12 * scale), dy, inner_bx - round(12 * scale), dy + 1,
            0, T.track, op * 0.45, 0, nil, nil, clip)
    end

    local function draw_switch(cx_right, cy_mid, is_on, is_hover)
        local sw = round(38 * scale)
        local sh = round(21 * scale)
        local sax = cx_right - sw
        local say = cy_mid - round(sh / 2)
        local r = round(sh / 2)
        local bg_c = is_on and (is_hover and T.fg_hover or T.fg) or T.track
        draw_rrect(ass, sax, say, cx_right, say + sh, r, bg_c, op * (is_on and 0.96 or 0.85), 0, nil, nil, clip)
        local pad = round(2.5 * scale)
        local kr = (sh - pad * 2) / 2
        local kx = is_on and (cx_right - pad - kr) or (sax + pad + kr)
        draw_rrect(ass, kx - kr, cy_mid - kr, kx + kr, cy_mid + kr, kr,
            is_on and T.fgt or T.surface, op, 0, nil, nil, clip)
    end

    local function draw_toggle_row(ry, rh, title, checked, id, on_click)
        local r = { ax = inner_ax + round(4 * scale), ay = ry + round(2 * scale), bx = inner_bx - round(4 * scale), by = ry + rh - round(2 * scale) }
        local hov = (P.hover_id == id)
        if hov then
            draw_rrect(ass, r.ax, r.ay, r.bx, r.by, round(8 * scale), T.surface_hover, op * 0.85, 0, nil, nil, clip)
        end
        local lx = inner_ax + round(14 * scale)
        local max_tw = inner_w - round(76 * scale)
        draw_txt(ass, lx, ry + rh / 2, 4,
            ass_escape(truncate_px(title, max_tw, round(13 * scale))),
            math.max(12, round(13 * scale)), T.bgt, op, false, nil, clip)
        draw_switch(inner_bx - round(14 * scale), ry + rh / 2, checked, hov)
        add_hitbox(id, r, on_click, true)
    end

    local function draw_segmented(sx, sy, sw, sh, items, active_val, id_prefix, on_select)
        local n = #items
        if n == 0 then return end
        draw_rrect(ass, sx, sy, sx + sw, sy + sh, round(9 * scale),
            T.bg, op * 0.95, 1, T.track, op * 0.45, clip)
        local pad = round(3 * scale)
        local item_w = (sw - pad * 2) / n
        for i, it in ipairs(items) do
            local iax = sx + pad + (i - 1) * item_w
            local ibx = iax + item_w
            local iay = sy + pad
            local iby = sy + sh - pad
            local active = (it.val == active_val)
            local hid = id_prefix .. "_" .. tostring(it.val)
            local hov = (P.hover_id == hid)
            if active then
                draw_rrect(ass, iax, iay, ibx, iby, round(7 * scale), T.fg, op * 0.96, 0, nil, nil, clip)
            elseif hov then
                draw_rrect(ass, iax, iay, ibx, iby, round(7 * scale), T.surface_hover, op * 0.9, 0, nil, nil, clip)
            end
            local fs = math.max(11, round(12.2 * scale))
            draw_txt(ass, (iax + ibx) / 2, (iay + iby) / 2, 5,
                ass_escape(truncate_px(it.label, item_w - round(8 * scale), fs)),
                fs, active and T.fgt or T.bgt, op, active, nil, clip)
            add_hitbox(hid, { ax = iax, ay = iay, bx = ibx, by = iby }, function() on_select(it.val) end, true)
        end
    end

    local function draw_btn(bx, by, bw, bh, icon, label, style, id, on_click)
        local r = { ax = bx, ay = by, bx = bx + bw, by = by + bh }
        local hov = (P.hover_id == id)
        local bg_c, bd_c, bd_w, txt_c, bg_op
        if style == "primary" then
            bg_c = hov and T.fg_hover or T.fg
            txt_c = T.fgt
            bg_op = op * (hov and 1.0 or 0.94)
            bd_w = 0
        elseif style == "soft" then
            bg_c = hov and T.fg or T.fg_soft
            txt_c = hov and T.fgt or T.fg
            bg_op = op * 0.95
            bd_w = 0
        elseif style == "danger" then
            bg_c = hov and T.error or T.bg
            txt_c = hov and "FFFFFF" or T.error
            bd_c = T.error
            bd_w = hov and 0 or 1
            bg_op = op * (hov and 0.92 or 0.9)
        else
            bg_c = hov and T.surface_hover or T.bg
            txt_c = T.bgt
            bd_c = T.track
            bd_w = 1
            bg_op = op * 0.95
        end
        draw_rrect(ass, bx, by, bx + bw, by + bh, round(8 * scale), bg_c, bg_op, bd_w, bd_c, op * 0.55, clip)

        local fs = math.max(11, round(12.2 * scale))
        local isz = math.max(13, round(14.5 * scale))
        local cx = bx + bw / 2
        local cy = by + bh / 2
        if icon and icon ~= "" then
            local gap = round(5 * scale)
            local lbl = truncate_px(label, bw - isz - gap - round(12 * scale), fs)
            local tw = estimate_em(lbl) * fs
            local sx = cx - (isz + gap + tw) / 2
            draw_txt(ass, sx + isz / 2, cy, 5, icon, isz, txt_c, op, false, "MaterialIconsRound-Regular", clip)
            draw_txt(ass, sx + isz + gap, cy, 4, ass_escape(lbl), fs, txt_c, op, style == "primary", nil, clip)
        else
            local lbl = truncate_px(label, bw - round(12 * scale), fs)
            draw_txt(ass, cx, cy, 5, ass_escape(lbl), fs, txt_c, op, style == "primary", nil, clip)
        end
        add_hitbox(id, r, on_click, true)
    end

    local function draw_status_line(sx, sy, sw, status, text)
        if not text or text == "" then return 0 end
        local h = round(26 * scale)
        local color = T.muted
        local icon = "info_outline"
        if status == "ok" then
            color = T.success
            icon = "check_circle"
        elseif status == "error" then
            color = T.error
            icon = "error_outline"
        elseif status == "update" or status == "testing" or status == "checking" or status == "loading" then
            color = T.fg
            icon = (status == "update") and "new_releases" or "autorenew"
        end
        draw_rrect(ass, sx, sy, sx + sw, sy + h, round(7 * scale), T.bg, op * 0.92, 1, color, op * 0.35, clip)
        local isz = math.max(12, round(13.5 * scale))
        local fs = math.max(10.5, round(11.5 * scale))
        draw_txt(ass, sx + round(14 * scale), sy + h / 2, 5, icon, isz, color, op, false, "MaterialIconsRound-Regular", clip)
        draw_txt(ass, sx + round(26 * scale), sy + h / 2, 4,
            ass_escape(truncate_px(text, sw - round(34 * scale), fs)), fs, color, op, false, nil, clip)
        return h
    end

    -- ================= TAB 1: 外观 =================
    if P.tab == "appearance" then
        section_header("主题配色")
        local theme_cards = (type(S.themes) == "table" and #S.themes > 0) and S.themes or FALLBACK_THEME_CARDS
        local cols = 3
        local gap = round(10 * scale)
        local card_w = (inner_w - gap * (cols - 1)) / cols
        local card_h = round(62 * scale)
        for i, tc in ipairs(theme_cards) do
            local col = (i - 1) % cols
            local row = math.floor((i - 1) / cols)
            local cx = inner_ax + col * (card_w + gap)
            local cy = y + row * (card_h + gap)
            local active = (T.id == tc.id)
            local hid = "theme_" .. tc.id
            local hov = (P.hover_id == hid)
            draw_rrect(ass, cx, cy, cx + card_w, cy + card_h, round(10 * scale),
                hov and T.surface_hover or T.surface, op * 0.98,
                active and 2 or 1, active and T.fg or T.track, op * (active and 0.95 or 0.45), clip)

            local sw_pad = round(9 * scale)
            local sw_ax = cx + sw_pad
            local sw_ay = cy + sw_pad
            local sw_bx = cx + card_w - sw_pad
            local sw_by = sw_ay + round(24 * scale)
            draw_rrect(ass, sw_ax, sw_ay, sw_bx, sw_by, round(6 * scale), tc.bg, op, 1, tc.bgt, op * 0.16, clip)
            draw_rrect(ass, sw_ax + round(6 * scale), sw_ay + round(6 * scale),
                sw_ax + round(34 * scale), sw_by - round(6 * scale), round(5 * scale), tc.fg, op, 0, nil, nil, clip)
            draw_rrect(ass, sw_ax + round(40 * scale), sw_ay + round(7 * scale),
                sw_bx - round(8 * scale), sw_by - round(7 * scale), round(4 * scale), tc.surface, op * 0.92, 0, nil, nil, clip)

            local name_fs = math.max(12, round(12.8 * scale))
            draw_txt(ass, sw_ax, sw_by + round(14 * scale), 4, ass_escape(tc.name),
                name_fs, active and T.fg or T.bgt, op, active, nil, clip)
            if active then
                draw_txt(ass, sw_bx - round(7 * scale), sw_by + round(14 * scale), 5, "check_circle",
                    math.max(13, round(14 * scale)), T.fg, op, false, "MaterialIconsRound-Regular", clip)
            end

            add_hitbox(hid, { ax = cx, ay = cy, bx = cx + card_w, by = cy + card_h }, function()
                mp.commandv("script-message-to", "theme_picker", "set", tc.id, "silent")
            end, true)
        end
        local theme_rows = math.ceil(#theme_cards / cols)
        y = y + theme_rows * card_h + (theme_rows - 1) * gap + round(18 * scale)

        section_header("界面字体")
        local font_card_h = round(74 * scale)
        draw_card_bg(y, font_card_h)
        local cur_font = P.ui_font or DEFAULT_FONT
        local is_def_ui = (cur_font == DEFAULT_FONT or cur_font == "")
        draw_txt(ass, inner_ax + round(14 * scale), y + round(19 * scale), 4,
            "界面字体", math.max(11.5, round(12.2 * scale)), T.muted, op, false, nil, clip)
        draw_txt(ass, inner_bx - round(14 * scale), y + round(19 * scale), 6,
            ass_escape(truncate_px(is_def_ui and "系统默认" or cur_font, inner_w * 0.62, round(12.2 * scale))),
            math.max(11.8, round(12.2 * scale)), T.fg, op, true, nil, clip)

        local f_gap = round(10 * scale)
        local f_pw = inner_w - round(28 * scale)
        local f_w1 = round(f_pw * 0.36)
        local f_w2 = f_pw - f_w1 - f_gap
        local f_y = y + round(35 * scale)
        local f_h = round(29 * scale)
        draw_btn(inner_ax + round(14 * scale), f_y, f_w1, f_h, "restart_alt", "系统默认",
            is_def_ui and "primary" or "neutral", "uifont_default", function()
                mp.commandv("script-message-to", "font_picker", "set-ui-font", DEFAULT_FONT, "silent")
            end)
        draw_btn(inner_ax + round(14 * scale) + f_w1 + f_gap, f_y, f_w2, f_h, "font_download",
            "选择字体…", is_def_ui and "soft" or "primary", "uifont_custom", function()
                open_font_picker_sub("ui")
            end)
        y = y + font_card_h + round(18 * scale)

        section_header("窗口")
        local win_h = round(44 * scale)
        draw_card_bg(y, win_h)
        draw_toggle_row(y, win_h, "窗口置顶", S.ontop, "toggle_ontop", function()
            S.ontop = not S.ontop
            prefs.ontop = S.ontop
            mp.set_property_bool("ontop", S.ontop)
            save_prefs()
            render_panel()
        end)
        y = y + win_h + round(12 * scale)

    -- ================= TAB 2: 播放与画质 =================
    elseif P.tab == "playback" then
        section_header("画质预设")
        local sh_presets = (type(S.shader.presets) == "table" and #S.shader.presets > 0)
            and S.shader.presets or FALLBACK_SHADER_PRESETS

        local p_cols = #sh_presets
        local p_gap = round(8 * scale)
        local p_w = (inner_w - p_gap * (p_cols - 1)) / p_cols
        local p_h = round(42 * scale)
        for i, sp in ipairs(sh_presets) do
            local px = inner_ax + (i - 1) * (p_w + p_gap)
            local py = y
            local active = (S.shader.preset == sp.id)
            local hid = "shader_" .. sp.id
            local hov = (P.hover_id == hid)
            draw_rrect(ass, px, py, px + p_w, py + p_h, round(9 * scale),
                active and T.fg_soft or (hov and T.surface_hover or T.surface), op * 0.98,
                active and 1.6 or 1, active and T.fg or T.track, op * (active and 0.95 or 0.45), clip)
            local tfs = math.max(11.5, round(12.5 * scale))
            draw_txt(ass, px + p_w / 2, py + p_h / 2, 5,
                ass_escape(truncate_px(sp.title or sp.id, p_w - round(10 * scale), tfs)),
                tfs, active and T.fg or T.bgt, op, active, nil, clip)
            add_hitbox(hid, { ax = px, ay = py, bx = px + p_w, by = py + p_h }, function()
                mp.commandv("script-message-to", "shader_presets", "select", sp.id, "silent")
            end, true)
        end
        y = y + p_h + round(10 * scale)

        local enh_row = round(44 * scale)
        draw_card_bg(y, enh_row * 2)
        draw_toggle_row(y, enh_row, "去色带", S.shader.deband, "shader_deband", function()
            mp.commandv("script-message-to", "shader_presets", "toggle-deband", "silent")
        end)
        draw_divider(y + enh_row)
        draw_toggle_row(y + enh_row, enh_row, "60fps 补帧", S.shader.memc, "shader_memc", function()
            mp.commandv("script-message-to", "shader_presets", "toggle-memc", "silent")
        end)
        y = y + enh_row * 2 + round(18 * scale)

        section_header("解码与音频")
        local hw_card_h = round(72 * scale)
        draw_card_bg(y, hw_card_h)
        draw_txt(ass, inner_ax + round(14 * scale), y + round(18 * scale), 4,
            "硬件解码", math.max(12, round(12.5 * scale)), T.bgt, op, false, nil, clip)
        draw_segmented(inner_ax + round(14 * scale), y + round(33 * scale),
            inner_w - round(28 * scale), round(29 * scale),
            {
                { val = "auto-copy", label = "软硬协同" },
                { val = "auto",      label = "纯硬解" },
                { val = "no",        label = "软解" },
            },
            S.hwdec, "hwdec", function(v)
                S.hwdec = v
                prefs.hwdec = v
                mp.set_property("hwdec", v)
                save_prefs()
                render_panel()
            end)
        y = y + hw_card_h + round(10 * scale)

        local devs = get_clean_audio_devices()
        local dev_row_h = round(34 * scale)
        local dev_card_h = round(30 * scale) + #devs * dev_row_h + round(6 * scale)
        draw_card_bg(y, dev_card_h)
        draw_txt(ass, inner_ax + round(14 * scale), y + round(18 * scale), 4,
            "音频输出", math.max(12, round(12.5 * scale)), T.bgt, op, false, nil, clip)
        local dy = y + round(32 * scale)
        for i, dev in ipairs(devs) do
            local active = (S.audio_device == dev.id)
            local hid = "audiodev_" .. i
            local hov = (P.hover_id == hid)
            local rr = { ax = inner_ax + round(8 * scale), ay = dy, bx = inner_bx - round(8 * scale), by = dy + dev_row_h - round(2 * scale) }
            if active then
                draw_rrect(ass, rr.ax, rr.ay, rr.bx, rr.by, round(7 * scale), T.fg_soft, op * 0.95, 0, nil, nil, clip)
            elseif hov then
                draw_rrect(ass, rr.ax, rr.ay, rr.bx, rr.by, round(7 * scale), T.surface_hover, op * 0.9, 0, nil, nil, clip)
            end
            local ic = active and "radio_button_checked" or "radio_button_unchecked"
            draw_txt(ass, rr.ax + round(16 * scale), (rr.ay + rr.by) / 2, 5, ic,
                math.max(13, round(15 * scale)), active and T.fg or T.muted, op, false, "MaterialIconsRound-Regular", clip)
            local dfs = math.max(11.5, round(12 * scale))
            draw_txt(ass, rr.ax + round(32 * scale), (rr.ay + rr.by) / 2, 4,
                ass_escape(truncate_px(dev.label, (rr.bx - rr.ax) - round(44 * scale), dfs)),
                dfs, active and T.fg or T.bgt, op, active, nil, clip)
            add_hitbox(hid, rr, function()
                S.audio_device = dev.id
                prefs.audio_device = dev.id
                mp.set_property("audio-device", dev.id)
                save_prefs()
                render_panel()
            end, true)
            dy = dy + dev_row_h
        end
        y = y + dev_card_h + round(18 * scale)

        section_header("播放")
        local hab_row = round(44 * scale)
        draw_card_bg(y, hab_row * 2)
        draw_toggle_row(y, hab_row, "记住播放进度", S.save_position_on_quit, "toggle_save_pos", function()
            S.save_position_on_quit = not S.save_position_on_quit
            prefs.save_position_on_quit = S.save_position_on_quit
            mp.set_property_bool("save-position-on-quit", S.save_position_on_quit)
            save_prefs()
            render_panel()
        end)
        draw_divider(y + hab_row)
        draw_toggle_row(y + hab_row, hab_row, "播完保持窗口", S.keep_open, "toggle_keep_open", function()
            S.keep_open = not S.keep_open
            prefs.keep_open = S.keep_open
            mp.set_property("keep-open", S.keep_open and "yes" or "no")
            save_prefs()
            render_panel()
        end)
        y = y + hab_row * 2 + round(12 * scale)

    -- ================= TAB 3: 弹幕 =================
    elseif P.tab == "danmaku" then
        section_header("弹幕 API")
        local has_dm_api = (type(S.danmaku.api_server) == "string" and S.danmaku.api_server ~= "")
        local has_dm_msg = (type(S.danmaku.api_test_message) == "string" and S.danmaku.api_test_message ~= "")
        local api_card_h = round((has_dm_msg and 124 or 92) * scale)
        draw_card_bg(y, api_card_h)

        local box_ax = inner_ax + round(14 * scale)
        local box_w = inner_w - round(28 * scale)
        local box_y = y + round(12 * scale)
        local box_h = round(34 * scale)
        local box_hov = (P.hover_id == "dm_api_box")
        draw_rrect(ass, box_ax, box_y, box_ax + box_w, box_y + box_h, round(8 * scale),
            box_hov and T.surface_hover or T.bg, op * 0.96, 1, box_hov and T.fg or T.track, op * 0.6, clip)
        local ufs = math.max(11.5, round(12 * scale))
        local url_disp = has_dm_api and S.danmaku.api_server or "未配置"
        draw_txt(ass, box_ax + round(12 * scale), box_y + box_h / 2, 4,
            ass_escape(truncate_px(url_disp, box_w - round(24 * scale), ufs)),
            ufs, has_dm_api and T.bgt or T.muted, op, false, nil, clip)
        add_hitbox("dm_api_box", { ax = box_ax, ay = box_y, bx = box_ax + box_w, by = box_y + box_h }, function()
            open_url_input("danmaku")
        end, true)

        local btn_y = box_y + box_h + round(10 * scale)
        local btn_h = round(29 * scale)
        local bgap = round(8 * scale)
        local bw4 = (box_w - bgap * 3) / 4
        draw_btn(box_ax, btn_y, bw4, btn_h, "edit", "编辑", "primary", "dm_api_edit", function()
            open_url_input("danmaku")
        end)
        draw_btn(box_ax + (bw4 + bgap), btn_y, bw4, btn_h, "content_paste", "粘贴", "soft", "dm_api_paste", function()
            local clip_txt = (mp.get_property("clipboard/text") or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if clip_txt == "" then
                S.danmaku.api_test_status = "error"
                S.danmaku.api_test_message = "剪贴板为空"
                render_panel()
                return
            end
            mp.commandv("script-message-to", "uosc_danmaku", "set-api-server-url", clip_txt, "silent")
        end)
        draw_btn(box_ax + (bw4 + bgap) * 2, btn_y, bw4, btn_h, "network_check", "测试", "neutral", "dm_api_test", function()
            mp.commandv("script-message-to", "uosc_danmaku", "test-api-server", "silent")
        end)
        draw_btn(box_ax + (bw4 + bgap) * 3, btn_y, bw4, btn_h, "delete_outline", "清空", "danger", "dm_api_clear", function()
            mp.commandv("script-message-to", "uosc_danmaku", "clear-api-server", "silent")
        end)

        if has_dm_msg then
            draw_status_line(box_ax, btn_y + btn_h + round(8 * scale), box_w,
                S.danmaku.api_test_status, S.danmaku.api_test_message)
        end
        y = y + api_card_h + round(12 * scale)

        local al_h = round(44 * scale)
        draw_card_bg(y, al_h)
        draw_toggle_row(y, al_h, "自动加载弹幕", S.danmaku.auto_load, "toggle_dm_auto", function()
            local nxt = not S.danmaku.auto_load
            S.danmaku.auto_load = nxt
            prefs.danmaku_auto_load = nxt
            save_prefs()
            mp.commandv("script-message-to", "uosc_danmaku", "set-auto-load", nxt and "true" or "false")
            render_panel()
        end)
        y = y + al_h + round(18 * scale)

        section_header("弹幕样式")
        local live_h = round(50 * scale)
        local live_hov = (P.hover_id == "dm_open_live_panel")
        draw_rrect(ass, inner_ax, y, inner_bx, y + live_h, round(10 * scale),
            live_hov and T.fg or T.fg_soft, op * 0.96, 1, T.fg, op * 0.35, clip)
        local l_txt_c = live_hov and T.fgt or T.fg
        draw_txt(ass, inner_ax + round(22 * scale), y + live_h / 2, 5, "tune",
            math.max(16, round(18 * scale)), l_txt_c, op, false, "MaterialIconsRound-Regular", clip)
        draw_txt(ass, inner_ax + round(42 * scale), y + round(live_h * 0.36), 4,
            "弹幕样式面板", math.max(12, round(13 * scale)), l_txt_c, op, true, nil, clip)
        local summary = string.format("%dpx · %d%% · 区域 %d%% · %ds",
            round(S.danmaku.fontsize or 36), round((S.danmaku.opacity or 0.78) * 100),
            round((S.danmaku.displayarea or 0.72) * 100), round(S.danmaku.scrolltime or 13))
        draw_txt(ass, inner_ax + round(42 * scale), y + round(live_h * 0.71), 4,
            ass_escape(summary), math.max(10.5, round(11 * scale)), l_txt_c, op * 0.85, false, nil, clip)
        draw_txt(ass, inner_bx - round(18 * scale), y + live_h / 2, 5, "chevron_right",
            math.max(16, round(18 * scale)), l_txt_c, op, false, "MaterialIconsRound-Regular", clip)
        add_hitbox("dm_open_live_panel", { ax = inner_ax, ay = y, bx = inner_bx, by = y + live_h }, function()
            close_panel(true, false)
            mp.commandv("script-message", "open_danmaku_style_menu")
        end, true)
        y = y + live_h + round(12 * scale)

        local dm_font_h = round(74 * scale)
        draw_card_bg(y, dm_font_h)
        local px = inner_ax + round(14 * scale)
        local pw = inner_w - round(28 * scale)
        local cur_dm_font = tostring(S.danmaku.fontname or DEFAULT_FONT)
        local is_def_dm = (cur_dm_font == DEFAULT_FONT or cur_dm_font == "")
        draw_txt(ass, px, y + round(19 * scale), 4, "弹幕字体", math.max(11.5, round(12.2 * scale)), T.muted, op, false, nil, clip)
        draw_txt(ass, px + pw, y + round(19 * scale), 6,
            ass_escape(truncate_px(is_def_dm and "系统默认" or cur_dm_font, pw * 0.60, round(12.2 * scale))),
            math.max(11.8, round(12.2 * scale)), T.fg, op, true, nil, clip)
        local df_gap = round(10 * scale)
        local df_w1 = round(pw * 0.36)
        local df_w2 = pw - df_w1 - df_gap
        draw_btn(px, y + round(35 * scale), df_w1, round(29 * scale), "restart_alt", "系统默认",
            is_def_dm and "primary" or "neutral", "dmfont_default", function()
                mp.commandv("script-message-to", "font_picker", "set-danmaku-font", DEFAULT_FONT, "silent")
            end)
        draw_btn(px + df_w1 + df_gap, y + round(35 * scale), df_w2, round(29 * scale), "font_download",
            "选择字体…", is_def_dm and "soft" or "primary", "dmfont_custom", function()
                open_font_picker_sub("dm")
            end)
        y = y + dm_font_h + round(12 * scale)

    -- ================= TAB 4: 跳过 OP/ED =================
    elseif P.tab == "skip" then
        section_header("跳过模式")
        local mode_h = round(56 * scale)
        draw_card_bg(y, mode_h)
        draw_segmented(inner_ax + round(14 * scale), y + round(12 * scale),
            inner_w - round(28 * scale), round(32 * scale),
            {
                { val = "prompt", label = "询问" },
                { val = "auto",   label = "自动" },
                { val = "off",    label = "关闭" },
            },
            S.skip.mode, "skip_mode", function(v)
                mp.commandv("script-message-to", "chapter_skip", "set-mode", v, "silent")
            end)
        y = y + mode_h + round(18 * scale)

        section_header("跳过范围")
        local sk_row = round(44 * scale)
        draw_card_bg(y, sk_row * 4)
        local skip_items = {
            { key = "skip_op",         title = "跳过片头",   val = S.skip.skip_op },
            { key = "skip_ed",         title = "跳过片尾",   val = S.skip.skip_ed },
            { key = "skip_preview",    title = "跳过预告",   val = S.skip.skip_preview },
            { key = "ed_next_episode", title = "片尾切下一集", val = S.skip.ed_next_episode },
        }
        for i, si in ipairs(skip_items) do
            local ry = y + (i - 1) * sk_row
            if i > 1 then draw_divider(ry) end
            draw_toggle_row(ry, sk_row, si.title, si.val, "skiptog_" .. si.key, function()
                mp.commandv("script-message-to", "chapter_skip", "toggle", si.key)
            end)
        end
        y = y + sk_row * 4 + round(18 * scale)

        section_header("自定义章节名")
        local cname_row = round(62 * scale)
        draw_card_bg(y, cname_row * 2)
        local cx = inner_ax + round(14 * scale)
        local cw = inner_w - round(28 * scale)
        local cname_items = {
            { kind = "op", title = "片头", val = tostring(S.skip.custom_op_names or "") },
            { kind = "ed", title = "片尾", val = tostring(S.skip.custom_ed_names or "") },
        }
        for i, ci in ipairs(cname_items) do
            local ry = y + (i - 1) * cname_row
            if i > 1 then draw_divider(ry) end
            draw_txt(ass, cx, ry + round(14 * scale), 4, ci.title,
                math.max(11.5, round(12 * scale)), T.muted, op, false, nil, clip)

            local has_val = (ci.val ~= "")
            local bgap = round(6 * scale)
            local edit_w = round(62 * scale)
            local clr_w = round(54 * scale)
            local box_w = cw - edit_w - clr_w - bgap * 2
            local box_y = ry + round(25 * scale)
            local box_h = round(28 * scale)
            local box_id = "skip_cname_box_" .. ci.kind
            local box_hov = (P.hover_id == box_id)
            draw_rrect(ass, cx, box_y, cx + box_w, box_y + box_h, round(7 * scale),
                box_hov and T.surface_hover or T.bg, op * 0.96, 1, box_hov and T.fg or T.track, op * 0.6, clip)
            local cfs = math.max(11, round(11.8 * scale))
            draw_txt(ass, cx + round(10 * scale), box_y + box_h / 2, 4,
                ass_escape(truncate_px(has_val and ci.val or "未设置", box_w - round(20 * scale), cfs)),
                cfs, has_val and T.bgt or T.muted, op, false, nil, clip)
            add_hitbox(box_id, { ax = cx, ay = box_y, bx = cx + box_w, by = box_y + box_h }, function()
                open_skip_name_input(ci.kind)
            end, true)

            draw_btn(cx + box_w + bgap, box_y, edit_w, box_h, nil, "编辑",
                "primary", "skip_cname_edit_" .. ci.kind, function()
                    open_skip_name_input(ci.kind)
                end)
            draw_btn(cx + box_w + bgap * 2 + edit_w, box_y, clr_w, box_h, nil, "清空",
                has_val and "danger" or "neutral", "skip_cname_clr_" .. ci.kind, function()
                    if has_val then
                        mp.commandv("script-message-to", "chapter_skip", "set-custom-names", ci.kind, "", "silent")
                    end
                end)
        end
        y = y + cname_row * 2 + round(12 * scale)

    -- ================= TAB 5: Bangumi =================
    elseif P.tab == "bangumi" then
        section_header("账号")
        local has_login_err = (not S.bangumi.logged_in and S.bangumi.login_status == "error"
            and type(S.bangumi.login_error) == "string" and S.bangumi.login_error ~= "")
        local acc_h = round((S.bangumi.logged_in and 66 or (has_login_err and 94 or 58)) * scale)
        draw_card_bg(y, acc_h)
        local bx = inner_ax + round(14 * scale)
        local bw = inner_w - round(28 * scale)
        if S.bangumi.logged_in then
            draw_rrect(ass, bx, y + round(15 * scale), bx + round(36 * scale), y + round(51 * scale),
                round(18 * scale), T.fg_soft, op, 0, nil, nil, clip)
            draw_txt(ass, bx + round(18 * scale), y + round(33 * scale), 5, "person",
                math.max(16, round(19 * scale)), T.fg, op, false, "MaterialIconsRound-Regular", clip)
            local disp_name = (S.bangumi.nickname ~= "" and S.bangumi.nickname) or S.bangumi.username
            draw_txt(ass, bx + round(48 * scale), y + round(25 * scale), 4,
                ass_escape(truncate_px(disp_name, bw - round(150 * scale), round(14 * scale))),
                math.max(12.5, round(13.5 * scale)), T.bgt, op, true, nil, clip)
            draw_txt(ass, bx + round(48 * scale), y + round(45 * scale), 4,
                ass_escape("@" .. tostring(S.bangumi.username or "")),
                math.max(11, round(11.5 * scale)), T.muted, op, false, nil, clip)
            draw_btn(bx + bw - round(92 * scale), y + round(19 * scale), round(92 * scale), round(28 * scale),
                "logout", "退出登录", "danger", "bgm_logout", function()
                    mp.commandv("script-message-to", "bangumi_sync", "logout", "silent")
                end)
        else
            local gap2 = round(10 * scale)
            local hw = (bw - gap2) / 2
            local login_lbl = (S.bangumi.login_status == "loading") and "验证中…" or "剪贴板登录"
            draw_btn(bx, y + round(13 * scale), hw, round(32 * scale), "login", login_lbl, "primary", "bgm_login_clip", function()
                mp.commandv("script-message-to", "bangumi_sync", "login-clipboard", "silent")
            end)
            draw_btn(bx + hw + gap2, y + round(13 * scale), hw, round(32 * scale), "open_in_new", "获取 Token", "soft", "bgm_open_token", function()
                mp.commandv("script-message-to", "bangumi_sync", "open-token-page")
            end)
            if has_login_err then
                draw_status_line(bx, y + round(54 * scale), bw, "error", S.bangumi.login_error)
            end
        end
        y = y + acc_h + round(18 * scale)

        section_header("同步")
        local rule_h = round(192 * scale)
        draw_card_bg(y, rule_h)
        draw_txt(ass, bx, y + round(18 * scale), 4, "同步模式", math.max(11.5, round(12 * scale)), T.muted, op, false, nil, clip)
        draw_segmented(bx, y + round(32 * scale), bw, round(30 * scale),
            {
                { val = "prompt", label = "询问" },
                { val = "auto",   label = "自动" },
                { val = "manual", label = "手动" },
            },
            S.bangumi.mode, "bgm_mode", function(v)
                mp.commandv("script-message-to", "bangumi_sync", "set-mode", v)
            end)

        draw_txt(ass, bx, y + round(77 * scale), 4, "提示时长", math.max(11.5, round(12 * scale)), T.muted, op, false, nil, clip)
        local t_presets = {
            { val = 3,  label = "3s" },
            { val = 5,  label = "5s" },
            { val = 8,  label = "8s" },
            { val = 12, label = "12s" },
            { val = 15, label = "15s" },
            { val = 0,  label = "常驻" },
        }
        local tg = round(6 * scale)
        local tw6 = (bw - tg * 5) / 6
        for i, tp in ipairs(t_presets) do
            local act = math.abs((tonumber(S.bangumi.prompt_timeout) or 5) - tp.val) < 0.05
            draw_btn(bx + (i - 1) * (tw6 + tg), y + round(91 * scale), tw6, round(28 * scale),
                nil, tp.label, act and "primary" or "neutral", "bgm_to_" .. tp.val, function()
                    mp.commandv("script-message-to", "bangumi_sync", "set-prompt-timeout", tostring(tp.val))
                end)
        end

        draw_txt(ass, bx, y + round(135 * scale), 4, "片尾提前触发", math.max(11.5, round(12 * scale)), T.muted, op, false, nil, clip)
        local r_presets = {
            { val = 60,  label = "60s" },
            { val = 90,  label = "90s" },
            { val = 120, label = "120s" },
            { val = 150, label = "150s" },
        }
        local rg = round(8 * scale)
        local rw4 = (bw - rg * 3) / 4
        for i, rp in ipairs(r_presets) do
            local act = (round(tonumber(S.bangumi.remaining_sec) or 90) == rp.val)
            draw_btn(bx + (i - 1) * (rw4 + rg), y + round(150 * scale), rw4, round(28 * scale),
                nil, rp.label, act and "primary" or "neutral", "bgm_rem_" .. rp.val, function()
                    mp.commandv("script-message-to", "bangumi_sync", "set-remaining-sec", tostring(rp.val))
                end)
        end
        y = y + rule_h + round(18 * scale)

        section_header("Bangumi API")
        local has_bgm_msg = (type(S.bangumi.mirror_message) == "string" and S.bangumi.mirror_message ~= "")
        local bm_h = round((has_bgm_msg and 124 or 92) * scale)
        draw_card_bg(y, bm_h)

        local mbox_y = y + round(12 * scale)
        local mbox_h = round(34 * scale)
        local mbox_hov = (P.hover_id == "bgm_api_box")
        draw_rrect(ass, bx, mbox_y, bx + bw, mbox_y + mbox_h, round(8 * scale),
            mbox_hov and T.surface_hover or T.bg, op * 0.96, 1, mbox_hov and T.fg or T.track, op * 0.6, clip)
        local murl = (S.bangumi.api_base ~= "" and S.bangumi.api_base) or DEFAULT_BGM_API
        local is_off = (murl == DEFAULT_BGM_API)
        local mufs = math.max(11.5, round(12 * scale))
        draw_txt(ass, bx + round(12 * scale), mbox_y + mbox_h / 2, 4,
            ass_escape(truncate_px(murl, bw - (is_off and round(66 * scale) or round(24 * scale)), mufs)),
            mufs, T.bgt, op, false, nil, clip)
        if is_off then
            draw_rrect(ass, bx + bw - round(46 * scale), mbox_y + round(7 * scale),
                bx + bw - round(8 * scale), mbox_y + mbox_h - round(7 * scale),
                round(5 * scale), T.fg_soft, op, 0, nil, nil, clip)
            draw_txt(ass, bx + bw - round(27 * scale), mbox_y + mbox_h / 2, 5, "官方",
                math.max(10, round(10.5 * scale)), T.fg, op, true, nil, clip)
        end
        add_hitbox("bgm_api_box", { ax = bx, ay = mbox_y, bx = bx + bw, by = mbox_y + mbox_h }, function()
            open_url_input("bangumi")
        end, true)

        local mby = mbox_y + mbox_h + round(10 * scale)
        local mbh = round(29 * scale)
        local mbg = round(8 * scale)
        local mbw4 = (bw - mbg * 3) / 4
        draw_btn(bx, mby, mbw4, mbh, "edit", "编辑", "primary", "bgm_api_edit", function()
            open_url_input("bangumi")
        end)
        draw_btn(bx + (mbw4 + mbg), mby, mbw4, mbh, "content_paste", "粘贴", "soft", "bgm_api_paste", function()
            mp.commandv("script-message-to", "bangumi_sync", "mirror-from-clipboard", "silent")
        end)
        draw_btn(bx + (mbw4 + mbg) * 2, mby, mbw4, mbh, "network_check", "测试", "neutral", "bgm_api_test", function()
            mp.commandv("script-message-to", "bangumi_sync", "test-mirror", "silent")
        end)
        draw_btn(bx + (mbw4 + mbg) * 3, mby, mbw4, mbh, "restart_alt", "恢复官方", is_off and "neutral" or "soft", "bgm_api_reset", function()
            mp.commandv("script-message-to", "bangumi_sync", "reset-mirror", "silent")
        end)
        if has_bgm_msg then
            draw_status_line(bx, mby + mbh + round(8 * scale), bw,
                S.bangumi.mirror_status, S.bangumi.mirror_message)
        end
        y = y + bm_h + round(12 * scale)

    -- ================= TAB 6: 工具与关于 =================
    elseif P.tab == "about" then
        section_header("关于")
        local has_upd_msg = (type(S.update_message) == "string" and S.update_message ~= "")
        local has_upd_det = (type(S.update_detail) == "string" and S.update_detail ~= "")
        local ab_h = round((110 + (has_upd_msg and 34 or 0) + (has_upd_det and 18 or 0)) * scale)
        draw_card_bg(y, ab_h)
        local ax = inner_ax + round(14 * scale)
        local aw = inner_w - round(28 * scale)

        draw_rrect(ass, ax, y + round(14 * scale), ax + round(40 * scale), y + round(54 * scale),
            round(11 * scale), T.fg_soft, op, 0, nil, nil, clip)
        draw_txt(ass, ax + round(20 * scale), y + round(34 * scale), 5, "play_circle_filled",
            math.max(20, round(23 * scale)), T.fg, op, false, "MaterialIconsRound-Regular", clip)
        draw_txt(ass, ax + round(52 * scale), y + round(24 * scale), 4,
            "柔雾瓷白 MPV", math.max(13, round(14.5 * scale)), T.bgt, op, true, nil, clip)
        local ver_str = APP_VERSION .. (S.local_commit and (" · " .. S.local_commit) or "")
            .. " · " .. REPO_OWNER .. "/" .. REPO_NAME
        draw_txt(ass, ax + round(52 * scale), y + round(45 * scale), 4,
            ass_escape(truncate_px(ver_str, aw - round(56 * scale), round(11.5 * scale))),
            math.max(10.5, round(11.5 * scale)), T.muted, op * 0.92, false, nil, clip)

        local ub_y = y + round(66 * scale)
        local ub_gap = round(10 * scale)
        local ub_w = (aw - ub_gap) / 2
        local chk_lbl = (S.update_status == "checking") and "检查中…" or "检查更新"
        draw_btn(ax, ub_y, ub_w, round(32 * scale), "system_update_alt", chk_lbl, "primary", "about_check_upd", function()
            check_for_updates()
        end)
        local repo_lbl = (S.update_status == "update") and "前往下载" or "GitHub 仓库"
        draw_btn(ax + ub_w + ub_gap, ub_y, ub_w, round(32 * scale), "open_in_new", repo_lbl,
            (S.update_status == "update") and "soft" or "neutral", "about_open_repo", function()
                open_url_external(S.update_url or REPO_HTML_URL)
            end)

        if has_upd_msg then
            local sh = draw_status_line(ax, ub_y + round(40 * scale), aw, S.update_status, S.update_message)
            if has_upd_det then
                draw_txt(ass, ax + round(6 * scale), ub_y + round(40 * scale) + sh + round(10 * scale), 4,
                    ass_escape(truncate_px(S.update_detail, aw - round(12 * scale), round(11 * scale))),
                    math.max(10, round(11 * scale)), T.muted, op * 0.9, false, nil, clip)
            end
        end
        y = y + ab_h + round(18 * scale)

        section_header("工具")
        local tool_cards = {
            { id = "tool_keys",    icon = "keyboard",    title = "快捷键",   desc = "Ctrl+I",          cmd = "script-binding uosc/keybinds" },
            { id = "tool_stats",   icon = "analytics",   title = "媒体统计", desc = "I",               cmd = "script-binding display-stats-toggle" },
            { id = "tool_cfgdir",  icon = "folder_open", title = "配置目录", desc = "portable_config", cmd = "script-binding uosc/open-config-directory" },
            { id = "tool_console", icon = "terminal",    title = "控制台",   desc = "`",               cmd = "script-binding commands/open" },
        }
        local tg2 = round(10 * scale)
        local tw2 = (inner_w - tg2) / 2
        local th2 = round(54 * scale)
        for i, tc in ipairs(tool_cards) do
            local col = (i - 1) % 2
            local row = math.floor((i - 1) / 2)
            local tx = inner_ax + col * (tw2 + tg2)
            local ty = y + row * (th2 + tg2)
            local hov = (P.hover_id == tc.id)
            draw_rrect(ass, tx, ty, tx + tw2, ty + th2, round(10 * scale),
                hov and T.surface_hover or T.surface, op * 0.98, 1, hov and T.fg or T.track, op * (hov and 0.65 or 0.45), clip)
            draw_rrect(ass, tx + round(12 * scale), ty + round(12 * scale),
                tx + round(42 * scale), ty + round(42 * scale), round(8 * scale),
                hov and T.fg or T.fg_soft, op * 0.95, 0, nil, nil, clip)
            draw_txt(ass, tx + round(27 * scale), ty + round(27 * scale), 5, tc.icon,
                math.max(15, round(17 * scale)), hov and T.fgt or T.fg, op, false, "MaterialIconsRound-Regular", clip)
            draw_txt(ass, tx + round(52 * scale), ty + round(20 * scale), 4,
                ass_escape(tc.title), math.max(12, round(12.8 * scale)), T.bgt, op, true, nil, clip)
            draw_txt(ass, tx + round(52 * scale), ty + round(38 * scale), 4,
                ass_escape(truncate_px(tc.desc, tw2 - round(60 * scale), round(10.8 * scale))),
                math.max(10, round(10.8 * scale)), T.muted, op * 0.9, false, nil, clip)
            add_hitbox(tc.id, { ax = tx, ay = ty, bx = tx + tw2, by = ty + th2 }, function()
                close_panel(true, false)
                mp.command(tc.cmd)
            end, true)
        end
        y = y + 2 * th2 + tg2 + round(12 * scale)
    end

    local total_h = (y - start_y) + round(22 * scale)
    local view_h = body_by - body_ay
    return math.max(0, total_h - view_h), total_h, view_h
end

-- ===================== Main Render =====================
render_panel = function()
    if P.opacity <= 0.005 then
        overlay.data = ""
        overlay:remove()
        return
    end

    local w, h = P.osd_w, P.osd_h
    local op = P.opacity
    local scale = clamp(0.76, math.min(w / 1280, h / 720), 1.50)

    local m_top = round(h * P.margin_top)
    local m_bot = round(h * P.margin_bottom)
    local m_left = round(w * P.margin_left)
    local m_right = round(w * P.margin_right)
    local vp_ax = m_left
    local vp_ay = m_top
    local vp_bx = w - m_right
    local vp_by = h - m_bot
    local vp_w = math.max(320, vp_bx - vp_ax)
    local vp_h = math.max(240, vp_by - vp_ay)

    local modal_w = math.min(round(760 * scale), round(vp_w - 36 * scale))
    local modal_h = math.min(round(520 * scale), round(vp_h - 30 * scale))
    local modal_ax = round(vp_ax + (vp_w - modal_w) / 2)
    local modal_ay = round(vp_ay + (vp_h - modal_h) / 2)
    local modal_bx = modal_ax + modal_w
    local modal_by = modal_ay + modal_h
    local radius = round(14 * scale)

    local sidebar_w = round(clamp(146 * scale, modal_w * 0.23, 184 * scale))
    local sidebar_bx = modal_ax + sidebar_w
    local header_h = round(48 * scale)
    local header_by = modal_ay + header_h

    P.modal_rect = { ax = modal_ax, ay = modal_ay, bx = modal_bx, by = modal_by }
    P.body_rect = { ax = sidebar_bx, ay = header_by, bx = modal_bx, by = modal_by }
    P.hitboxes = {}

    local ass = assdraw.ass_new()

    -- 1. Backdrop scrim
    draw_rrect(ass, 0, 0, w, h, 0, T.curtain, op * (T.is_dark and 0.52 or 0.34))

    -- 2. Elevation shadow
    draw_rrect(ass, modal_ax - round(2 * scale), modal_ay + round(8 * scale),
        modal_bx + round(2 * scale), modal_by + round(14 * scale),
        radius + 2, T.shadow, math.min(0.45, op * 0.10 * T.shadow_mult))
    draw_rrect(ass, modal_ax, modal_ay + round(3 * scale),
        modal_bx, modal_by + round(6 * scale),
        radius, T.shadow, math.min(0.45, op * 0.11 * T.shadow_mult))

    -- 3. Modal base container
    draw_rrect(ass, modal_ax, modal_ay, modal_bx, modal_by, radius, T.bg, op * 0.98, 1, T.track, op * 0.55)

    -- 4. Left sidebar surface
    local sb_clip = string.format("\\clip(%d,%d,%d,%d)", modal_ax + 1, modal_ay + 1, sidebar_bx, modal_by - 1)
    draw_rrect(ass, modal_ax, modal_ay, sidebar_bx + radius, modal_by, radius,
        T.surface, op * (T.is_dark and 0.60 or 0.72), 0, nil, nil, sb_clip)
    draw_rrect(ass, sidebar_bx, modal_ay + round(10 * scale), sidebar_bx + 1, modal_by - round(10 * scale),
        0, T.track, op * 0.5)

    -- 5. Left sidebar title & navigation tabs
    local sb_pad = round(12 * scale)
    draw_txt(ass, modal_ax + sb_pad + round(12 * scale), modal_ay + round(24 * scale), 5, "settings",
        math.max(16, round(18 * scale)), T.fg, op, false, "MaterialIconsRound-Regular")
    draw_txt(ass, modal_ax + sb_pad + round(28 * scale), modal_ay + round(24 * scale), 4,
        "设置", math.max(14, round(15.5 * scale)), T.bgt, op, true)
    draw_txt(ass, modal_ax + sb_pad + round(4 * scale), modal_ay + round(44 * scale), 4,
        "瓷白 MPV · " .. APP_VERSION, math.max(10, round(10.5 * scale)), T.muted, op * 0.85, false)

    local nav_y = modal_ay + round(64 * scale)
    local nav_h = round(39 * scale)
    local nav_gap = round(4 * scale)
    for _, tab in ipairs(TABS) do
        local active = (P.tab == tab.id)
        local hid = "nav_" .. tab.id
        local hov = (P.hover_id == hid)
        local nr = { ax = modal_ax + sb_pad, ay = nav_y, bx = sidebar_bx - sb_pad, by = nav_y + nav_h }
        if active then
            draw_rrect(ass, nr.ax, nr.ay, nr.bx, nr.by, round(9 * scale), T.fg_soft, op * 0.98)
            draw_rrect(ass, nr.ax + round(3 * scale), nr.ay + round(9 * scale),
                nr.ax + round(6.5 * scale), nr.by - round(9 * scale), round(2 * scale), T.fg, op)
        elseif hov then
            draw_rrect(ass, nr.ax, nr.ay, nr.bx, nr.by, round(9 * scale), T.surface_hover, op * 0.9)
        end
        local c = active and T.fg or T.bgt
        draw_txt(ass, nr.ax + round(21 * scale), (nr.ay + nr.by) / 2, 5, tab.icon,
            math.max(15, round(16.5 * scale)), active and T.fg or T.muted, op, false, "MaterialIconsRound-Regular")
        draw_txt(ass, nr.ax + round(36 * scale), (nr.ay + nr.by) / 2, 4,
            ass_escape(tab.title), math.max(12, round(13 * scale)), c, op, active)
        add_hitbox(hid, nr, function()
            if P.tab ~= tab.id then
                P.scroll_by_tab[P.tab] = P.scroll_y
                P.tab = tab.id
                P.scroll_y = P.scroll_by_tab[tab.id] or 0
                prefs.last_tab = tab.id
                save_prefs()
                if tab.id == "about" then ensure_local_git_commit() end
                render_panel()
            end
        end, false)
        nav_y = nav_y + nav_h + nav_gap
    end

    -- 6. Right fixed header
    local cur_tab = TAB_BY_ID[P.tab] or TABS[1]
    local hdr_x = sidebar_bx + round(20 * scale)
    draw_txt(ass, hdr_x, modal_ay + header_h / 2, 4,
        ass_escape(cur_tab.title), math.max(15, round(16.5 * scale)), T.bgt, op, true)

    -- Close × button
    local cls_sz = round(28 * scale)
    local cls_r = {
        ax = modal_bx - round(16 * scale) - cls_sz,
        ay = modal_ay + round((header_h - cls_sz) / 2),
        bx = modal_bx - round(16 * scale),
        by = modal_ay + round((header_h + cls_sz) / 2),
    }
    local cls_hov = (P.hover_id == "modal_close")
    if cls_hov then
        draw_rrect(ass, cls_r.ax, cls_r.ay, cls_r.bx, cls_r.by, round(8 * scale), T.error, op * 0.92)
    end
    draw_txt(ass, (cls_r.ax + cls_r.bx) / 2, (cls_r.ay + cls_r.by) / 2, 5, "close",
        math.max(15, round(16.5 * scale)), cls_hov and "FFFFFF" or T.muted, op, false, "MaterialIconsRound-Regular")
    add_hitbox("modal_close", cls_r, function() close_panel(false, false) end, false)

    draw_rrect(ass, sidebar_bx + round(14 * scale), header_by, modal_bx - round(14 * scale), header_by + 1,
        0, T.track, op * 0.48)

    -- 7. Scrollable body content
    local max_scroll, total_h, view_h = draw_body_widgets(ass, sidebar_bx, modal_bx, header_by + 1, modal_by - round(6 * scale), scale, op)
    P.max_scroll = max_scroll
    if P.scroll_y > max_scroll then
        P.scroll_y = max_scroll
        P.hitboxes = {}
        render_panel()
        return
    end

    -- 8. Scrollbar
    if max_scroll > 2 and total_h > view_h then
        local sb_x = modal_bx - round(7 * scale)
        local sb_w = round(3.5 * scale)
        local track_ay = header_by + round(8 * scale)
        local track_by = modal_by - round(12 * scale)
        local track_h = track_by - track_ay
        local thumb_h = math.max(round(26 * scale), round(track_h * (view_h / total_h)))
        local frac = clamp(0, P.scroll_y / max_scroll, 1)
        local thumb_ay = track_ay + round((track_h - thumb_h) * frac)
        draw_rrect(ass, sb_x, track_ay, sb_x + sb_w, track_by, sb_w / 2, T.track, op * 0.32)
        draw_rrect(ass, sb_x, thumb_ay, sb_x + sb_w, thumb_ay + thumb_h, sb_w / 2, T.muted, op * 0.55)
    end

    overlay.res_x = w
    overlay.res_y = h
    overlay.data = ass.text
    overlay:update()
end

-- ===================== Key Bindings & Mouse Input =====================
local function unbind_keys()
    if not P.keys_bound then return end
    P.keys_bound = false
    mp.disable_key_bindings("settings_center")
end

local function scroll_by(delta)
    if P.max_scroll <= 0 then return end
    local nxt = clamp(0, P.scroll_y + delta, P.max_scroll)
    if nxt ~= P.scroll_y then
        P.scroll_y = nxt
        local hb = find_hitbox(P.mx, P.my)
        P.hover_id = hb and hb.id or nil
        render_panel()
    end
end

local function on_left_down()
    if not P.open then return end
    local pos = mp.get_property_native("mouse-pos")
    local mx = (pos and pos.x) or P.mx
    local my = (pos and pos.y) or P.my
    P.mx, P.my = mx, my

    if not pt_in(mx, my, P.modal_rect) then
        close_panel(false, false)
        return
    end

    local hb = find_hitbox(mx, my)
    if hb and hb.on_click then
        hb.on_click()
    end
end

local function bind_keys()
    mp.set_key_bindings({
        { "MBTN_LEFT",  function() end, on_left_down },
        { "MBTN_RIGHT", function() close_panel(false, false) end },
        { "WHEEL_UP",   function() scroll_by(-48) end },
        { "WHEEL_DOWN", function() scroll_by(48) end },
        { "UP",         function() scroll_by(-48) end },
        { "DOWN",       function() scroll_by(48) end },
        { "PGUP",       function() scroll_by(-220) end },
        { "PGDWN",      function() scroll_by(220) end },
        { "ESC",        function() close_panel(false, false) end },
    }, "settings_center", "force")
    mp.enable_key_bindings("settings_center", "")
    P.keys_bound = true
end

local function start_fade(target, on_done)
    if P.fade_timer then P.fade_timer:kill(); P.fade_timer = nil end
    local from = P.opacity
    if math.abs(target - from) < 0.005 then
        P.opacity = target
        render_panel()
        if on_done then on_done() end
        return
    end
    local t0 = mp.get_time()
    local dur = (target > from) and 0.14 or 0.11
    P.fade_timer = mp.add_periodic_timer(0.016, function()
        local p = clamp(0, (mp.get_time() - t0) / dur, 1)
        if target > from then
            P.opacity = from + (target - from) * (1 - (1 - p) ^ 3)
        else
            P.opacity = from * (1 - p) ^ 2
        end
        if p >= 1 then
            P.opacity = target
            if P.fade_timer then P.fade_timer:kill(); P.fade_timer = nil end
            render_panel()
            if on_done then on_done() end
        else
            render_panel()
        end
    end)
end

close_panel = function(immediate, keep_sub_flag)
    if not keep_sub_flag then
        P.awaiting_sub_return = nil
    end
    if not P.open and P.opacity <= 0.005 then return end
    P.open = false
    P.hover_id = nil
    unbind_keys()
    mp.commandv("script-message-to", "uosc", "external-popup", "settings_center", "false", "false")
    update_uosc_button()
    if immediate then
        if P.fade_timer then P.fade_timer:kill(); P.fade_timer = nil end
        P.opacity = 0
        render_panel()
    else
        start_fade(0, function()
            overlay.data = ""
            overlay:remove()
        end)
    end
end

open_panel = function(tab_id)
    local was_open = P.open

    if type(tab_id) == "string" and TAB_BY_ID[tab_id] then
        if was_open and P.tab ~= tab_id then
            P.scroll_by_tab[P.tab] = P.scroll_y
        end
        P.tab = tab_id
        prefs.last_tab = tab_id
        save_prefs()
    elseif not TAB_BY_ID[P.tab] then
        P.tab = prefs.last_tab or "appearance"
    end
    P.scroll_y = P.scroll_by_tab[P.tab] or 0
    P.awaiting_sub_return = nil
    if P.tab == "about" then ensure_local_git_commit() end

    P.osd_w = mp.get_property_number("osd-width", P.osd_w) or P.osd_w
    P.osd_h = mp.get_property_number("osd-height", P.osd_h) or P.osd_h
    S.ontop = mp.get_property_bool("ontop", false)
    S.hwdec = mp.get_property("hwdec", "auto-copy") or "auto-copy"
    S.audio_device = mp.get_property("audio-device", "auto") or "auto"
    S.audio_devices = mp.get_property_native("audio-device-list") or {}
    S.save_position_on_quit = mp.get_property_bool("save-position-on-quit", true)
    local ko = mp.get_property("keep-open", "yes")
    S.keep_open = (ko == "yes" or ko == "always")

    if was_open then
        P.opacity = 1
        render_panel()
        return
    end

    mp.commandv("script-message-to", "uosc", "close-menu")
    mp.commandv("script-message-to", "speed_menu", "close")
    mp.commandv("script-message-to", "uosc_danmaku", "close_danmaku_style_panel")

    P.open = true
    P.prev_menu_type = mp.get_property_native("user-data/uosc/menu/type")
    mp.commandv("script-message-to", "uosc", "external-popup", "settings_center", "true", "false")
    bind_keys()
    update_uosc_button()
    start_fade(1)
end

-- ===================== Script Messages =====================
mp.register_script_message("open", function(tab_id)
    open_panel(tab_id)
end)

mp.register_script_message("toggle", function(tab_id)
    if P.open then
        if type(tab_id) == "string" and TAB_BY_ID[tab_id] and P.tab ~= tab_id then
            P.tab = tab_id
            P.scroll_y = P.scroll_by_tab[tab_id] or 0
            prefs.last_tab = tab_id
            save_prefs()
            if tab_id == "about" then ensure_local_git_commit() end
            render_panel()
        else
            close_panel(false, false)
        end
    else
        open_panel(tab_id)
    end
end)

mp.register_script_message("close", function()
    close_panel(false, false)
end)

mp.register_script_message("uosc-close-popups", function()
    close_panel(true, false)
end)

mp.register_script_message("submit-url", function(kind, raw_url)
    local trimmed = tostring(raw_url or ""):gsub("^%s+", ""):gsub("%s+$", "")
    mp.commandv("script-message-to", "uosc", "close-menu")
    if kind == "danmaku" then
        mp.commandv("script-message-to", "uosc_danmaku", "set-api-server-url", trimmed, "silent")
    elseif kind == "bangumi" then
        if trimmed == "" then
            mp.commandv("script-message-to", "bangumi_sync", "reset-mirror", "silent")
        else
            mp.commandv("script-message-to", "bangumi_sync", "set-mirror-url", trimmed, "silent")
        end
    end
end)

mp.register_script_message("submit-skip-names", function(kind, raw_val)
    mp.commandv("script-message-to", "uosc", "close-menu")
    if kind == "op" or kind == "ed" then
        mp.commandv("script-message-to", "chapter_skip", "set-custom-names", kind, tostring(raw_val or ""), "silent")
    end
end)

mp.register_script_message("return-from-sub", function(tab_id)
    local target = P.awaiting_sub_return or tab_id
    P.awaiting_sub_return = nil
    if target and TAB_BY_ID[target] then
        mp.add_timeout(0.05, function()
            open_panel(target)
        end)
    end
end)

mp.register_script_message("uosc-version", update_uosc_button)

-- ===================== Property Observers =====================
mp.observe_property("osd-width", "number", function(_, v)
    if v and v > 0 then P.osd_w = v; if P.open then render_panel() end end
end)
mp.observe_property("osd-height", "number", function(_, v)
    if v and v > 0 then P.osd_h = v; if P.open then render_panel() end end
end)
mp.observe_property("osd-font", "string", function(_, v)
    if v and v ~= "" then P.ui_font = v; if P.open then render_panel() end end
end)
mp.observe_property("video-margin-ratio-top", "number", function(_, v)
    P.margin_top = v or 0; if P.open then render_panel() end
end)
mp.observe_property("video-margin-ratio-left", "number", function(_, v)
    P.margin_left = v or 0; if P.open then render_panel() end
end)
mp.observe_property("video-margin-ratio-right", "number", function(_, v)
    P.margin_right = v or 0; if P.open then render_panel() end
end)
mp.observe_property("video-margin-ratio-bottom", "number", function(_, v)
    P.margin_bottom = v or 0; if P.open then render_panel() end
end)

mp.observe_property("user-data/porcelain/themes", "native", function(_, list)
    if type(list) == "table" and #list > 0 then
        S.themes = list
        if P.open and P.tab == "appearance" then render_panel() end
    end
end)

mp.observe_property("user-data/porcelain/theme", "native", function(_, t)
    if type(t) ~= "table" then return end
    for _, k in ipairs({
        "id", "is_dark", "bg", "surface", "surface_hover", "fg", "fg_hover", "fg_soft",
        "fgt", "bgt", "muted", "track", "curtain", "success", "error", "error_hover",
        "shadow", "shadow_mult",
    }) do
        if t[k] ~= nil then T[k] = t[k] end
    end
    if P.open or P.opacity > 0.01 then render_panel() end
end)

mp.observe_property("user-data/porcelain/shader-state", "native", function(_, st)
    if type(st) == "table" then
        S.shader = st
        if P.open and P.tab == "playback" then render_panel() end
    end
end)

mp.observe_property("user-data/porcelain/chapter-skip-state", "native", function(_, st)
    if type(st) == "table" then
        S.skip = st
        if P.open and P.tab == "skip" then render_panel() end
    end
end)

mp.observe_property("user-data/porcelain/danmaku-state", "native", function(_, st)
    if type(st) == "table" then
        S.danmaku = st
        if P.open and P.tab == "danmaku" then render_panel() end
    end
end)

mp.observe_property("user-data/porcelain/bangumi-state", "native", function(_, st)
    if type(st) == "table" then
        S.bangumi = st
        if P.open and P.tab == "bangumi" then render_panel() end
    end
end)

mp.observe_property("audio-device", "string", function(_, v)
    if v and v ~= "" then
        S.audio_device = v
        if P.open and P.tab == "playback" then render_panel() end
    end
end)

mp.observe_property("audio-device-list", "native", function(_, v)
    if type(v) == "table" then
        S.audio_devices = v
        if P.open and P.tab == "playback" then render_panel() end
    end
end)

mp.observe_property("ontop", "bool", function(_, v)
    S.ontop = (v == true)
    if P.open and P.tab == "appearance" then render_panel() end
end)

mp.observe_property("hwdec", "string", function(_, v)
    if v and v ~= "" then
        S.hwdec = v
        if P.open and P.tab == "playback" then render_panel() end
    end
end)

mp.observe_property("user-data/uosc/menu/type", "native", function(_, val)
    if P.open and val ~= nil and val ~= "" and val ~= P.prev_menu_type then
        close_panel(true, false)
    end
    P.prev_menu_type = val
end)

mp.observe_property("mouse-pos", "native", function(_, pos)
    if type(pos) ~= "table" or not pos.x or not pos.y then return end
    P.mx, P.my = pos.x, pos.y
    if not P.open then return end
    local hb = find_hitbox(P.mx, P.my)
    local nid = hb and hb.id or nil
    if nid ~= P.hover_id then
        P.hover_id = nid
        render_panel()
    end
end)

-- ===================== Startup Init =====================
load_prefs()
P.tab = prefs.last_tab or "appearance"
apply_persisted_mpv_prefs()
update_uosc_button()
mp.add_timeout(0.6, update_uosc_button)
