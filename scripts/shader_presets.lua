--[[
    画质着色器预设管理（固定 4 档 + 去色带 + 60fps 补帧，自动持久化）
    - 快捷键：A 上一个预设 / D 下一个预设 / Shift+A 打开画质菜单
    - 控制栏按钮：button:shader_preset
    - 持久化：~~/saved-shader-preset.json
]]

local mp = require("mp")
local utils = require("mp.utils")
local msg = require("mp.msg")

local STATE_PATH = mp.command_native({"expand-path", "~~/saved-shader-preset.json"})
local DEBAND_SHADER = "~~/shaders/Deband/hdeband.glsl"
local MEMC_VF = 'vapoursynth="~~/vs/MEMC_MVT_LQ.vpy"'

local PRESETS = {
    {
        id = "none",
        title = "原画",
        badge = nil,
        shaders = {},
    },
    {
        id = "a4k_fast",
        title = "Anime4K 轻量",
        badge = "A4K",
        shaders = {
            "~~/shaders/Anime4K/Anime4K_Restore_CNN_M.glsl",
            "~~/shaders/Anime4K/Anime4K_Upscale_CNN_x2_M.glsl",
        },
    },
    {
        id = "a4k_hq",
        title = "Anime4K 高清",
        badge = "A4K+",
        shaders = {
            "~~/shaders/Anime4K/Anime4K_Restore_CNN_L.glsl",
            "~~/shaders/Anime4K/Anime4K_Upscale_GAN_x2_M.glsl",
        },
    },
    {
        id = "a4k_restore",
        title = "老番修复",
        badge = "FIX",
        shaders = {
            "~~/shaders/Anime4K/Anime4K_Denoise_Bilateral_Mode.glsl",
            "~~/shaders/Anime4K/Anime4K_Restore_GAN_UL_R2.glsl",
            "~~/shaders/Anime4K/Anime4K_Upscale_CNN_x2_M.glsl",
        },
    },
}

local LEGACY_FALLBACK = {
    qcom = "a4k_fast",
    a4k_aio = "a4k_hq",
    artcnn = "a4k_hq",
    fsrcnnx = "a4k_hq",
    custom = "a4k_hq",
}

local state = {
    preset = "a4k_hq",
    deband = false,
    memc = false,
}

local function find_preset(id)
    for idx, p in ipairs(PRESETS) do
        if p.id == id then return p, idx end
    end
    return PRESETS[1], 1
end

local function load_state()
    local f = io.open(STATE_PATH, "rb")
    if not f then return end
    local raw = f:read("*a")
    f:close()
    if not raw or raw == "" then return end
    local parsed = utils.parse_json(raw)
    if type(parsed) ~= "table" then return end

    if type(parsed.deband) == "boolean" then state.deband = parsed.deband end
    if type(parsed.memc) == "boolean" then state.memc = parsed.memc end

    if type(parsed.preset) == "string" then
        for _, p in ipairs(PRESETS) do
            if p.id == parsed.preset then
                state.preset = p.id
                return
            end
        end
        if LEGACY_FALLBACK[parsed.preset] then
            state.preset = LEGACY_FALLBACK[parsed.preset]
        end
    end
end

local function save_state()
    local encoded = utils.format_json({
        preset = state.preset,
        deband = state.deband,
        memc = state.memc,
    })
    if not encoded then return end
    local tmp = STATE_PATH .. ".tmp"
    local f = io.open(tmp, "wb")
    if f then
        f:write(encoded)
        f:close()
        os.remove(STATE_PATH)
        if os.rename(tmp, STATE_PATH) then return end
    end
    local f2 = io.open(STATE_PATH, "wb")
    if not f2 then
        msg.warn("无法保存着色器状态: " .. STATE_PATH)
        return
    end
    f2:write(encoded)
    f2:close()
end

local function publish_state()
    local out_presets = {}
    for i, p in ipairs(PRESETS) do
        out_presets[i] = {
            id = p.id,
            title = p.title,
            badge = p.badge,
        }
    end
    mp.set_property_native("user-data/porcelain/shader-state", {
        preset = state.preset,
        deband = state.deband == true,
        memc = state.memc == true,
        presets = out_presets,
    })
end

local function update_uosc_button()
    local p = find_preset(state.preset)
    local has_shaders = #p.shaders > 0
    local is_active = has_shaders or state.deband or state.memc
    local badge = has_shaders and p.badge or nil
    if state.memc then
        badge = badge and (badge .. "·60") or "60"
    end
    mp.commandv("script-message-to", "uosc", "set-button", "shader_preset", utils.format_json({
        icon = "auto_fix_high",
        active = is_active,
        badge = badge,
        tooltip = "画质 · " .. p.title,
        command = "script-message-to shader_presets open-menu"
    }))
end

local function apply_state(show_osd)
    local p = find_preset(state.preset)
    local list = {}
    for _, s in ipairs(p.shaders) do
        table.insert(list, mp.command_native({"expand-path", s}))
    end
    if state.deband then
        table.insert(list, mp.command_native({"expand-path", DEBAND_SHADER}))
    end

    mp.set_property_native("glsl-shaders", list)

    if state.memc then
        mp.commandv("vf", "set", MEMC_VF)
    else
        local vf_list = mp.get_property_native("vf") or {}
        for _, v in ipairs(vf_list) do
            if v.name == "vapoursynth" then
                mp.commandv("vf", "clr", "")
                break
            end
        end
    end

    update_uosc_button()
    publish_state()

    if show_osd then
        local extra = {}
        if state.deband then table.insert(extra, "去色带") end
        if state.memc then table.insert(extra, "60fps 补帧") end
        local suffix = #extra > 0 and (" + " .. table.concat(extra, " · ")) or ""
        mp.osd_message("画质：" .. p.title .. suffix, 2.0)
    end
end

local function open_menu(action)
    if (not action or action == "open-menu") and mp.get_property_native("user-data/uosc/menu/type") == "shader_presets_menu" then
        mp.commandv("script-message-to", "uosc", "close-menu")
        return
    end
    local items = {}
    for i, p in ipairs(PRESETS) do
        local selected = (p.id == state.preset)
        table.insert(items, {
            title = p.title,
            icon = selected and "radio_button_checked" or "radio_button_unchecked",
            active = selected,
            separator = (i == #PRESETS),
            value = { "script-message-to", "shader_presets", "select", p.id }
        })
    end

    table.insert(items, {
        title = "去色带",
        hint = state.deband and "开" or "关",
        icon = state.deband and "check_box" or "check_box_outline_blank",
        active = state.deband,
        keep_open = true,
        value = { "script-message-to", "shader_presets", "toggle-deband" }
    })
    table.insert(items, {
        title = "60fps 补帧",
        hint = state.memc and "开" or "关",
        icon = state.memc and "check_box" or "check_box_outline_blank",
        active = state.memc,
        keep_open = true,
        separator = true,
        value = { "script-message-to", "shader_presets", "toggle-memc" }
    })
    table.insert(items, {
        title = "画质设置…",
        icon = "settings",
        value = { "script-message-to", "settings_center", "open", "playback" }
    })

    local menu = {
        type = "shader_presets_menu",
        title = "画质预设",
        items = items
    }
    mp.commandv("script-message-to", "uosc", action or "open-menu", utils.format_json(menu))
end

local function refresh_open_menu()
    if mp.get_property_native("user-data/uosc/menu/type") == "shader_presets_menu" then
        open_menu("update-menu")
    end
end

local function select_preset(id, mode)
    local p = find_preset(id)
    state.preset = p.id
    save_state()
    apply_state(mode ~= "silent")
    refresh_open_menu()
end

local function cycle_preset(delta)
    local _, idx = find_preset(state.preset)
    local next_idx = ((idx - 1 + delta) % #PRESETS) + 1
    select_preset(PRESETS[next_idx].id)
end

mp.register_script_message("open-menu", function() open_menu("open-menu") end)
mp.register_script_message("select", select_preset)
mp.register_script_message("prev", function() cycle_preset(-1) end)
mp.register_script_message("next", function() cycle_preset(1) end)
mp.register_script_message("toggle-deband", function(mode)
    state.deband = not state.deband
    save_state()
    apply_state(mode ~= "silent")
    refresh_open_menu()
end)
mp.register_script_message("toggle-memc", function(mode)
    state.memc = not state.memc
    save_state()
    apply_state(mode ~= "silent")
    refresh_open_menu()
end)
mp.register_script_message("uosc-version", update_uosc_button)

load_state()
apply_state(false)
mp.add_timeout(0.6, update_uosc_button)
