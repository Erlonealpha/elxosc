-- Common action labels shared by Material consumers.
---@namespace elxosc
---@using elxosc
---@using elxosc.material

local localization_mod = require 'src.widgets.localizations'
local locale_mod = require 'src.foundation.locale'

local Localizations = localization_mod.Localizations
local LocalizationsDelegate = localization_mod.LocalizationsDelegate

---@class mod.src.material.localizations
local M = {}

---@class material.ActionLabels
---@field translate MessageTranslator
---@field cancel    string
---@field close     string
---@field save      string
---@field discard   string
---@field reset     string

local actions = { 'cancel', 'close', 'save', 'discard', 'reset' }
local english = {
    cancel = 'Cancel',
    close = 'Close',
    save = 'Save',
    discard = 'Discard',
    reset = 'Reset',
    ['settings.modified'] = 'Modified',
    ['settings.preview'] = 'Preview',
    ['settings.restart'] = 'Restart',
    ['settings.readonly'] = 'Readonly',
    ['settings.invalid_number'] = 'Enter a valid number',
    ['settings.invalid_value'] = 'Invalid value',
    ['settings.empty'] = 'No configuration items registered.',
    ['settings.unsaved'] = 'Unsaved changes: {count}',
    ['settings.clean'] = 'All changes saved',
    ['settings.reset'] = 'Items reset: {count}',
    ['settings.discarded'] = 'Changes discarded: {count}',
    ['settings.saved'] = 'Saved to backend',
    ['settings.save_failed'] = 'Save failed: {error}'
}
local chinese = {
    cancel = '取消',
    close = '关闭',
    save = '保存',
    discard = '放弃',
    reset = '重置',
    ['settings.modified'] = '已修改',
    ['settings.preview'] = '预览',
    ['settings.restart'] = '需重启',
    ['settings.readonly'] = '只读',
    ['settings.invalid_number'] = '请输入有效数字',
    ['settings.invalid_value'] = '输入值无效',
    ['settings.empty'] = '尚未注册配置项。',
    ['settings.unsaved'] = '{count} 项未保存',
    ['settings.clean'] = '已保存所有更改',
    ['settings.reset'] = '已重置 {count} 项设置',
    ['settings.discarded'] = '已放弃 {count} 项更改',
    ['settings.saved'] = '已保存设置',
    ['settings.save_failed'] = '保存失败：{error}'
}

---@class material.MaterialLocalizations
local MaterialLocalizations = {}

---@return MessageCatalog
function MaterialLocalizations.catalog()
    local copy = { en = {}, ['zh-Hans'] = {} }
    for tag, catalog in pairs({ en = english, ['zh-Hans'] = chinese }) do
        for key, message in pairs(catalog) do
            copy[tag][key] = message
        end
    end
    return copy
end

---@param overrides  MessageCatalog?
---@param on_invalid fun(tag: string, key: string)?
---@return LocalizationsDelegate
function MaterialLocalizations.delegate(overrides, on_invalid)
    return LocalizationsDelegate({
        domain = 'material',
        locales = { en = english, ['zh-Hans'] = chinese },
        overrides = overrides,
        on_invalid = on_invalid
    })
end

local default_translate = MaterialLocalizations.delegate():translator(locale_mod.Locale('en'))

---@param context BuildContext?
---@return MessageTranslator
function MaterialLocalizations.translator(context)
    local scope = context and Localizations.maybe_of(context)
    return scope and scope:translator('material', default_translate) or default_translate
end

---@param context BuildContext?
---@param key     string
---@param args    MessageArguments?
---@return string
function MaterialLocalizations.translate(context, key, args)
    return MaterialLocalizations.translator(context)(key, args)
end

---@param context BuildContext
---@return ActionLabels
function MaterialLocalizations.of(context)
    local tr = MaterialLocalizations.translator(context)
    local labels = { translate = tr }
    for _, key in ipairs(actions) do
        labels[key] = tr(key)
    end
    return labels --[[@as ActionLabels]]
end

M.MaterialLocalizations = MaterialLocalizations
return M
