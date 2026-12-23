-- Shared language environment for the player, settings and extension entries.
---@namespace elxosc
---@using elxosc
---@using elxosc.player

local locale_mod = require 'src.foundation.locale'
local localization_mod = require 'src.widgets.localizations'
local material_mod = require 'src.material.localizations'
local scope_mod = require 'config.src.scope'
local schema = require 'player.src.config_schema'
local mpv_schema = require 'player.src.mpv_config_schema'
local zh_settings = require 'player.src.settings_zh_hans'

local Locale = locale_mod.Locale
local Localizations = localization_mod.Localizations
local Delegate = localization_mod.LocalizationsDelegate
local ConfigWatch = scope_mod.ConfigWatch
local pairs = pairs
local table = table

---@class mod.player.src.localizations
local M = {}

---@class player.LanguagePacks
---@field auto    string
---@field names   table<string, string>
---@field domains table<string, MessageCatalog>
---@field warn?   fun(message: string)

---@class player.PlayerLanguages
---@field auto      Locale
---@field names     table<string, string>
---@field delegates LocalizationsDelegate[]

---@type table<string, string>
local en = {
    ['settings.categories.extensions.label'] = 'Extensions',
    ['settings.categories.extensions.description'] = 'Configuration registered by Define extensions.',
    ['settings.unsaved_title'] = 'Unsaved Changes',
    ['settings.unsaved_body'] = 'Unsaved changes: {count}. Save before closing?',
    ['settings.discard_close'] = 'Discard & Close',
    ['settings.save_close'] = 'Save & Close',
    ['settings.reset_title'] = 'Reset All Settings',
    ['settings.reset_body'] = 'Restore all writable settings to their defaults? Click Save & Apply afterwards to persist.',
    ['settings.reset_all'] = 'Reset All',
    ['settings.reset_category'] = 'Reset Category',
    ['settings.apply'] = 'Save & Apply',
    ['settings.restart'] = 'Restart required',
    ['settings.restart_hint'] = 'Some modified options take effect after restarting mpv.',
    ['settings.preview_hint'] = 'Changes preview live; Save & Apply writes to disk.',
    ['settings.saved'] = 'Saved settings to disk',
    ['settings.save_failed'] = 'Save failed: {error}',
    ['settings.discarded'] = 'Changes discarded: {count}',
    ['settings.reset_done'] = 'Settings restored to defaults: {count}',
    ['settings.category_done'] = '{category}: {count} restored to defaults',
    ['controls.info_unavailable'] = 'Player information unavailable',
    ['controls.chapters'] = 'Chapter list',
    ['controls.shuffled'] = 'Playlist shuffled',
    ['controls.playlist_unavailable'] = 'Playlist selector unavailable',
    ['controls.first_unavailable'] = 'Playlist first-item action unavailable',
    ['controls.last_unavailable'] = 'Playlist last-item action unavailable',
    ['controls.navigation_unavailable'] = 'Chapter navigation unavailable',
    ['controls.chapter_unavailable'] = 'Chapter selector unavailable',
    ['controls.audio_unavailable'] = 'Audio selector unavailable',
    ['controls.audio_loader'] = 'External audio-track loader unavailable',
    ['controls.no_audio'] = 'No audio available',
    ['controls.subtitle_unavailable'] = 'Subtitle selector unavailable',
    ['controls.no_subtitles'] = 'No subtitles available',
    ['controls.device_unavailable'] = 'Audio-device selector unavailable',
    ['controls.loop_off'] = 'Disable loop',
    ['controls.loop'] = 'Loop',
    ['controls.unpin'] = 'Unpin window',
    ['controls.pin'] = 'Keep on top',
    ['controls.info'] = 'Player information',
    ['controls.no_info'] = 'Information unavailable',
    ['controls.screenshot'] = 'Screenshot',
    ['controls.no_screenshot'] = 'Screenshot unavailable',
    ['controls.extensions'] = 'Extensions',
    ['download.start'] = 'Download',
    ['download.unavailable'] = 'Download unavailable',
    ['download.loading'] = 'Download capability is loading',
    ['download.busy'] = 'Downloading...',
    ['download.already'] = 'Already downloaded',
    ['download.url'] = 'Download URL unavailable',
    ['download.reason'] = 'Download unavailable: {reason}',
    ['download.error'] = 'Download failed: {reason}',
    ['download.progress'] = 'Download in progress',
    ['download.completed'] = 'Download completed',
    ['download.failed'] = 'Download failed',
    ['tracks.audio'] = 'Audio',
    ['tracks.sub'] = 'Subtitles',
    ['tracks.off'] = '{label} off',
    ['tracks.list'] = '{label}: {tracks}',
    ['tracks.unavailable'] = '{label}: unavailable',
    ['media.buffering'] = 'Buffering...',
    ['media.idle'] = 'Drop files or URLs here to play',
    ['links.none'] = 'No links found',
    ['links.unselected'] = 'No link is selected',
    ['links.selected'] = 'Link {index}/{total}: {url}',
    ['controls.settings'] = 'Settings',
    ['controls.settings_disabled'] = 'Settings unavailable',
    ['settings.title'] = 'Settings',
    ['settings.auto'] = 'Automatic',
    ['settings.unavailable'] = '{tag} (unavailable)',
    ['settings.unsaved'] = '{count} unsaved'
}
---@type table<string, string>
local zh = {
    ['settings.categories.extensions.label'] = '扩展',
    ['settings.categories.extensions.description'] = '由 Define 扩展注册的设置。',
    ['settings.unsaved_title'] = '有未保存的更改',
    ['settings.unsaved_body'] = '有 {count} 项更改尚未保存。要在关闭前保存吗？',
    ['settings.discard_close'] = '放弃并关闭',
    ['settings.save_close'] = '保存并关闭',
    ['settings.reset_title'] = '重置全部设置',
    ['settings.reset_body'] = '将所有可写设置恢复为默认值？重置后点击“保存并应用”以保存更改。',
    ['settings.reset_all'] = '全部重置',
    ['settings.reset_category'] = '重置本分类',
    ['settings.apply'] = '保存并应用',
    ['settings.restart'] = '需要重启',
    ['settings.restart_hint'] = '部分更改将在重启 mpv 后生效。',
    ['settings.preview_hint'] = '更改即时预览，点击“保存并应用”写入配置文件。',
    ['settings.saved'] = '已保存设置',
    ['settings.save_failed'] = '保存失败：{error}',
    ['settings.discarded'] = '已放弃 {count} 项未保存的更改',
    ['settings.reset_done'] = '已将 {count} 项设置恢复为默认值',
    ['settings.category_done'] = '已将“{category}”的 {count} 项设置恢复为默认值',
    ['controls.info_unavailable'] = '播放器信息不可用',
    ['controls.chapters'] = '章节列表',
    ['controls.shuffled'] = '已打乱播放列表',
    ['controls.playlist_unavailable'] = '播放列表选择器不可用',
    ['controls.first_unavailable'] = '无法跳到播放列表首项',
    ['controls.last_unavailable'] = '无法跳到播放列表末项',
    ['controls.navigation_unavailable'] = '章节导航不可用',
    ['controls.chapter_unavailable'] = '章节选择器不可用',
    ['controls.audio_unavailable'] = '音轨选择器不可用',
    ['controls.audio_loader'] = '无法加载外部音轨',
    ['controls.no_audio'] = '无可用音轨',
    ['controls.subtitle_unavailable'] = '字幕选择器不可用',
    ['controls.no_subtitles'] = '无可用字幕',
    ['controls.device_unavailable'] = '音频设备选择器不可用',
    ['controls.loop_off'] = '关闭循环',
    ['controls.loop'] = '循环播放',
    ['controls.unpin'] = '取消置顶',
    ['controls.pin'] = '窗口置顶',
    ['controls.info'] = '播放器信息',
    ['controls.no_info'] = '信息不可用',
    ['controls.screenshot'] = '截图',
    ['controls.no_screenshot'] = '截图不可用',
    ['controls.extensions'] = '扩展',
    ['download.start'] = '下载',
    ['download.unavailable'] = '无法下载',
    ['download.loading'] = '正在检查下载功能',
    ['download.busy'] = '正在下载…',
    ['download.already'] = '已下载',
    ['download.url'] = '下载地址不可用',
    ['download.reason'] = '无法下载：{reason}',
    ['download.error'] = '下载失败：{reason}',
    ['download.progress'] = '正在下载',
    ['download.completed'] = '下载完成',
    ['download.failed'] = '下载失败',
    ['tracks.audio'] = '音轨',
    ['tracks.sub'] = '字幕',
    ['tracks.off'] = '{label}已关闭',
    ['tracks.list'] = '{label}：{tracks}',
    ['tracks.unavailable'] = '{label}：不可用',
    ['media.buffering'] = '正在缓冲…',
    ['media.idle'] = '将文件或网址拖到此处播放',
    ['links.none'] = '未找到链接',
    ['links.unselected'] = '未选择链接',
    ['links.selected'] = '链接 {index}/{total}：{url}',
    ['controls.settings'] = '设置',
    ['controls.settings_disabled'] = '设置不可用',
    ['settings.title'] = '设置',
    ['settings.auto'] = '自动',
    ['settings.unavailable'] = '{tag}（不可用）',
    ['settings.unsaved'] = '{count} 项未保存'
}

local choice_names = {
    original = '完整',
    reduced = '精简',
    auto = '自动',
    yes = '是',
    no = '否',
    relative = '相对',
    absolute = '绝对',
    gap = '间隔',
    bar = '条形',
    ['single-bar'] = '单线',
    triangle = '三角形',
    dynamic = '动态',
    fixed = '固定（时:分:秒）',
    linear = '线性',
    logarithmic = '对数',
    hover_and_click = '悬停或点击',
    hover = '仅悬停',
    click = '仅点击',
    subtitles = '含字幕',
    video = '仅视频',
    window = '窗口',
    ['each-frame'] = '逐帧',
    always = '始终',
    never = '从不',
    system = '跟随系统',
    inf = '无限',
    force = '强制',
    default = '默认',
    ['auto-safe'] = '自动（安全）',
    audio = '音频',
    ['high-quality'] = '高画质',
    fast = '快速',
    ['low-latency'] = '低延迟',
    stereo = '立体声',
    exact = '精确',
    fuzzy = '模糊',
    all = '全部',
    scale = '缩放',
    strip = '去除样式',
    single = '单实例',
    multi = '多实例',
    queue = '加入队列',
    session = '本次会话',
    ['height-session'] = '本次会话高度',
    ['height-always'] = '始终保持高度',
    ['width-session'] = '本次会话宽度',
    ['width-always'] = '始终保持宽度'
}

for key, value in pairs(zh_settings) do
    zh[key] = value
end
for _, category in ipairs(schema.CATEGORIES) do
    local prefix = 'settings.categories.' .. category.id
    en[prefix .. '.label'] = category.label
    en[prefix .. '.description'] = category.description
end
for _, specs in ipairs({ schema.ALL_SPECS, mpv_schema.MPV_SPECS, mpv_schema.MPVNET_SPECS }) do
    for _, spec in ipairs(specs) do
        local meta = assert(spec.meta)
        local prefix = 'settings.' .. spec.namespace .. '.' .. spec.name
        en[prefix .. '.label'] = meta.label
        en[prefix .. '.description'] = meta.description
        en['settings.groups.' .. meta.group] = meta.group
        for _, value in ipairs(spec.choices or {}) do
            local key = prefix .. '.choices.' .. value
            en[key] = (meta.choice_labels or {})[value] or value
            zh[key] = choice_names[value] or en[key]
        end
    end
end
zh['settings.player.layout.window_top_bar.choices.yes'] = '始终'
zh['settings.player.layout.window_top_bar.choices.no'] = '从不'
zh['settings.mpvnet.start-size.choices.video'] = '视频尺寸'

---@return MessageCatalog
function M.catalog()
    local copy = { en = {}, ['zh-Hans'] = {} }
    for tag, catalog in pairs({ en = en, ['zh-Hans'] = zh }) do
        for key, message in pairs(catalog) do
            copy[tag][key] = message
        end
    end
    return copy
end

---@param packs LanguagePacks?
---@return PlayerLanguages
function M.create(packs)
    local names = { en = 'English', ['zh-Hans'] = '简体中文' }
    local domains = packs and packs.domains or {}
    for tag, name in pairs(packs and packs.names or {}) do
        names[tag] = names[tag] or name
    end
    local function reporter(domain)
        return function (tag, key)
            if packs and packs.warn then
                packs.warn('elxosc: invalid translation ' .. tag .. '.json ' .. domain .. '/' .. key)
            end
        end
    end
    local delegates = {
        Delegate({
            domain = 'player',
            locales = { en = en, ['zh-Hans'] = zh },
            overrides = domains.player,
            on_invalid = reporter('player')
        }),
        material_mod.MaterialLocalizations.delegate(domains.material, reporter('material'))
    }
    return { auto = Locale(packs and packs.auto or 'en'), names = names, delegates = delegates }
end

local defaults = M.create()

---@param languages  PlayerLanguages?
---@param extensions LocalizationsDelegate[]
---@return PlayerLanguages
function M.with_extensions(languages, extensions)
    local base = languages or defaults
    local delegates = {}
    for _, list in ipairs({ base.delegates, extensions }) do
        for _, delegate in ipairs(list) do
            delegates[#delegates + 1] = delegate
        end
    end
    return { auto = base.auto, names = base.names, delegates = delegates }
end

---@param resources PlayerLanguages
---@param value     any
---@return Locale
local function active_locale(resources, value)
    return value and value ~= 'auto' and Locale(value) or resources.auto
end

--- Resolve asynchronous messages at delivery, without retaining a widget context.
---@param languages PlayerLanguages?
---@param store     config.ConfigStore?
---@param key       string
---@return string
function M.message(languages, store, key)
    local resources = languages or defaults
    local value = store and store:has('core.locale') and store:get('core.locale')
    return assert(resources.delegates[1]):translate(active_locale(resources, value), key)
end

---@param languages PlayerLanguages?
---@param store     config.ConfigStore?
---@param child     Widget
---@return Widget
function M.wrap(languages, store, child)
    local resources = languages or defaults
    local function build(_, value)
        local locale = active_locale(resources, value)
        return Localizations({
            locale = locale,
            delegates = resources.delegates,
            names = resources.names,
            child = child
        })
    end
    if store and store:has('core.locale') then
        return ConfigWatch({ store = store, config_key = 'core.locale', builder = build })
    end
    return build(nil, nil)
end

---@class player.PlayerLabels
---@field settings_title       string
---@field settings_tooltip     string
---@field settings_unavailable string
---@field translate            MessageTranslator

---@class player.PlayerLocalizations
local PlayerLocalizations = {}
local default_translate = assert(defaults.delegates[1]):translator(defaults.auto)

---@param scope Localizations?
---@return MessageTranslator
local function player_translator(scope)
    return scope and scope:translator('player', default_translate) or default_translate
end

---@param context BuildContext?
---@return MessageTranslator
function PlayerLocalizations.translator(context)
    return player_translator(context and Localizations.maybe_of(context))
end

---@param context BuildContext?
---@return PlayerLabels
function PlayerLocalizations.of(context)
    local translate = PlayerLocalizations.translator(context)
    return {
        settings_title = translate('settings.title'),
        settings_tooltip = translate('controls.settings'),
        settings_unavailable = translate('controls.settings_disabled'),
        translate = translate
    }
end

--- Resolve only the presentation copy. Explicit descriptor literals supersede embedded keys.
---@param context     BuildContext
---@param ignore_meta boolean?
---@return fun(item: config.ConfigItem, meta: table<string, any>, external?: table<string, any>)
function M.descriptor_resolver(context, ignore_meta)
    local scope = Localizations.maybe_of(context)
    return function (item, meta, external)
        local extension = item.key:match('^ext%.([^.]+)%.')
        local domain = meta.locale_domain or (extension and 'extension.' .. extension or 'player')
        local prefix = 'settings.' .. item.key
        local builtin = not ignore_meta and en[prefix .. '.label'] ~= nil
        if not scope then
            return
        end
        local tr = scope:translator(domain)
        for _, field in ipairs({ 'label', 'description', 'group' }) do
            local key = meta[field .. '_key']
            if not key and builtin then
                key = field == 'group' and 'settings.groups.' .. tostring(meta.group) or prefix .. '.' .. field
            end
            if external and external[field] and not external[field .. '_key'] then
                key = nil
            end
            if type(key) == 'string' then
                meta[field] = tr(key, nil, meta[field])
            end
        end
        if (builtin or meta.choice_keys) and not (external and external.choice_labels and not external.choice_keys) then
            local choices = item:get_choices()
            if choices then
                local translated = {}
                for _, value in ipairs(choices) do
                    local key = (meta.choice_keys or {})[value] or prefix .. '.choices.' .. tostring(value)
                    translated[value] = tr(key, nil, (meta.choice_labels or {})[value] or tostring(value))
                end
                meta.choice_labels = translated
            end
        end
    end
end

---@param context BuildContext
---@param current string
---@return { value: string, label: string } []
function M.choices(context, current)
    local scope = Localizations.maybe_of(context)
    local names = scope and scope:language_names() or defaults.names
    local translate = player_translator(scope)
    local items = {}
    for tag, label in pairs(names) do
        items[#items + 1] = { value = tag, label = label }
    end
    table.sort(items, function (left, right)
        return left.value < right.value
    end)
    table.insert(items, 1, { value = 'auto', label = translate('settings.auto') })
    if current ~= 'auto' and not names[current] then
        items[#items + 1] = { value = current, label = translate('settings.unavailable', { tag = current }) }
    end
    return items
end

M.PlayerLocalizations = PlayerLocalizations
return M
