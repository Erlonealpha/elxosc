-- Resource declarations are copied and validated once. Only lookups depend on the widget tree.
---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local locale_mod = require 'src.foundation.locale'
local provider_mod = require 'src.widgets.provider'

local Locale = locale_mod.Locale
local Provider = provider_mod.Provider
local raise = std.raise
local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local table = table
local setmetatable = setmetatable

---@class mod.src.widgets.localizations
local M = {}

---@alias MessageArguments table<string, string | number>
---@alias MessageCatalog table<string, table<string, string>>
---@alias MessageTranslator fun(key: string, args?: MessageArguments, fallback?: string): string

---@class _LocalizationsDelegateOptions
---@field domain      string
---@field fallback?   string
---@field locales     MessageCatalog
---@field overrides?  MessageCatalog
---@field on_invalid? fun(tag: string, key: string)

---@class TranslationCoverage
---@field exists  boolean
---@field covered string[]
---@field invalid string[]
---@field missing string[]

-- Store literal fragments and parameter names separately. A replacement containing braces
-- or percent escapes is always a literal and is never parsed a second time.
---@class _MessageTemplate
---@field parts      string[]
---@field parameters table<integer, string>
---@field signature  string

---@param message string
---@return _MessageTemplate?
local function compile(message)
    if type(message) ~= 'string' or not message:find('%S') then
        return nil
    end
    local parts, parameters, names, seen = {}, {}, {}, {}
    local cursor = 1
    while true do
        local pos = message:find('[{}]', cursor)
        if not pos then
            parts[#parts + 1] = message:sub(cursor)
            break
        end
        local pair = message:sub(pos, pos + 1)
        if pair == '{{' or pair == '}}' then
            parts[#parts + 1] = message:sub(cursor, pos)
            cursor = pos + 2
        else
            local _, stop, name = message:find('^{([a-zA-Z_][a-zA-Z_0-9]*)}', pos)
            if not stop then
                return nil
            end
            parts[#parts + 1] = message:sub(cursor, pos - 1)
            parameters[#parts] = name
            if not seen[name] then
                names[#names + 1] = name
                seen[name] = true
            end
            cursor = stop + 1
        end
    end
    table.sort(names)
    if #names == 0 and #parts > 1 then
        parts = { table.concat(parts) }
    end
    return { parts = parts, parameters = parameters, signature = table.concat(names, ',') }
end

---@param template _MessageTemplate
---@param args     MessageArguments?
---@return string
local function render(template, args)
    if template.signature == '' then
        return assert(template.parts[1])
    end
    local output = {}
    for index, text in ipairs(template.parts) do
        output[#output + 1] = text
        local name = template.parameters[index]
        if name then
            local value = args and args[name]
            if type(value) ~= 'string' and type(value) ~= 'number' then
                raise(std.ValueError('missing or invalid message argument: ' .. name))
            end
            output[#output + 1] = tostring(value)
        end
    end
    return table.concat(output)
end

---@alias _MessageLayer table<string, _MessageTemplate>
---@alias _CompiledCatalog table<string, _MessageLayer>

---@class _MessageBinding
---@field layers    _MessageLayer[]
---@field translate MessageTranslator
---@field defaults? table<MessageTranslator, MessageTranslator>

---@class LocalizationsDelegate: std.object
---@field domain             string
---@field fallback           string
---@field private _locales   _CompiledCatalog
---@field private _overrides _CompiledCatalog
---@field private _invalid   table<string, table<string, boolean>>
---@field private _bindings  table<Locale, _MessageBinding>
---@overload fun(options: _LocalizationsDelegateOptions): self
local LocalizationsDelegate = std.class.new('LocalizationsDelegate')

---@param options _LocalizationsDelegateOptions
function LocalizationsDelegate:__init(options)
    if type(options) ~= 'table' or type(options.domain) ~= 'string'
        or options.domain == '' or type(options.locales) ~= 'table' then
        raise(std.TypeError('LocalizationsDelegate requires a domain and locales'))
    end
    self.domain = options.domain
    self.fallback = Locale(options.fallback or 'en').tag
    self._locales = {}
    self._overrides = {}
    self._invalid = {}
    self._bindings = setmetatable({}, { __mode = 'k' })
    for raw, messages in pairs(options.locales) do
        local tag = Locale(raw).tag
        if self._locales[tag] or type(messages) ~= 'table' then
            raise(std.ValueError('duplicate or invalid locale: ' .. tag))
        end
        local catalog = {}
        for key, value in pairs(messages) do
            local template = compile(value)
            if type(key) ~= 'string' or key == '' or not template then
                raise(std.ValueError('invalid localized message: ' .. tostring(key)))
            end
            catalog[key] = template
        end
        self._locales[tag] = catalog
    end
    local base = self._locales[self.fallback]
    if not base then
        raise(std.ValueError('missing fallback locale: ' .. self.fallback))
    end
    for _, catalog in pairs(self._locales) do
        for key, template in pairs(catalog) do
            if not base[key] or template.signature ~= base[key].signature then
                raise(std.ValueError('incompatible localized message: ' .. key))
            end
        end
    end
    for raw, messages in pairs(options.overrides or {}) do
        local tag = Locale(raw).tag
        local valid, invalid = {}, {}
        for key, value in pairs(messages) do
            local template = compile(value)
            if base[key] and template and template.signature == base[key].signature then
                valid[key] = template
            else
                invalid[key] = true
                if options.on_invalid then
                    options.on_invalid(tag, key)
                end
            end
        end
        self._overrides[tag] = valid
        self._invalid[tag] = invalid
    end
end

---@param tag string
---@return TranslationCoverage
function LocalizationsDelegate:inspect(tag)
    local normalized = Locale(tag).tag
    local covered = self._overrides[normalized]
    local invalid = self._invalid[normalized] or {}
    local report = { exists = covered ~= nil, covered = {}, invalid = {}, missing = {} }
    for key in pairs(self._locales[self.fallback]) do
        if not invalid[key] then
            local list = covered and covered[key] and report.covered or report.missing
            list[#list + 1] = key
        end
    end
    for key in pairs(invalid) do
        report.invalid[#report.invalid + 1] = key
    end
    table.sort(report.covered)
    table.sort(report.missing)
    table.sort(report.invalid)
    return report
end

--- Keep only the ordered catalogs, never the locale, widget or call arguments.
---@param layers   _MessageLayer[]
---@param default? MessageTranslator
---@return MessageTranslator
local function bind(layers, default)
    return function (key, args, fallback)
        for _, layer in ipairs(layers) do
            local template = layer[key]
            if template then
                return render(template, args)
            end
        end
        return fallback or (default and default(key, args)) or key
    end
end

---@param binding  _MessageBinding
---@param default? MessageTranslator
---@return MessageTranslator
local function translator_for(binding, default)
    if not default then
        return binding.translate
    end
    -- A composed function closes over its default. Do not retain caller-owned callbacks.
    local defaults = binding.defaults or setmetatable({}, { __mode = 'kv' })
    binding.defaults = defaults
    local tr = defaults[default]
    if not tr then
        tr = bind(binding.layers, default)
        defaults[default] = tr
    end
    return tr
end

---@param locale   Locale
---@param default? MessageTranslator
---@return MessageTranslator
function LocalizationsDelegate:translator(locale, default)
    local binding = self._bindings[locale]
    if not binding then
        ---@type _MessageLayer[]
        local layers = {}
        for _, tag in ipairs(locale:candidates(self.fallback)) do
            local overrides = self._overrides[tag]
            local messages = self._locales[tag]
            if overrides then
                layers[#layers + 1] = overrides
            end
            if messages then
                layers[#layers + 1] = messages
            end
        end
        binding = { layers = layers, translate = bind(layers) }
        self._bindings[locale] = binding
    end
    return translator_for(binding, default)
end

---@param locale   Locale
---@param key      string
---@param args     MessageArguments?
---@param fallback string?
---@return string
function LocalizationsDelegate:translate(locale, key, args, fallback)
    return self:translator(locale)(key, args, fallback)
end

---@class _LocalizationsOptions: _ProviderOptions
---@field names?    table<string, string>
---@field locale    Locale
---@field delegates LocalizationsDelegate[]

---@class Localizations: Provider
---@field private _names   table<string, string>
---@field locale           Locale
---@field private _domains table<string, LocalizationsDelegate>
---@overload fun(options: _LocalizationsOptions): self
local Localizations = std.class.new('Localizations', Provider)
local LocalizationsClass = Localizations --[[@as std.class]]

---@param options _LocalizationsOptions
function Localizations:__init(options)
    if type(options) ~= 'table' or not dataclass.isinstance(options.locale, Locale)
        or type(options.delegates) ~= 'table' then
        raise(std.TypeError('Localizations requires a Locale and delegates'))
    end
    self.key = options.key
    self.child = options.child
    self.locale = options.locale
    self._names = {}
    for tag, name in pairs(options.names or {}) do
        self._names[tag] = name
    end
    self._domains = {}
    for _, delegate in ipairs(options.delegates) do
        if not std.isinstance(delegate, LocalizationsDelegate) or self._domains[delegate.domain] then
            raise(std.ValueError('invalid or duplicate localization delegate'))
        end
        self._domains[delegate.domain] = delegate
    end
end

---@param old_widget Localizations
---@return boolean
function Localizations:update_should_notify(old_widget)
    for tag, name in pairs(self._names) do
        if old_widget._names[tag] ~= name then
            return true
        end
    end
    for tag in pairs(old_widget._names) do
        if not self._names[tag] then
            return true
        end
    end
    if self.locale ~= old_widget.locale then
        return true
    end
    for domain, delegate in pairs(self._domains) do
        if old_widget._domains[domain] ~= delegate then
            return true
        end
    end
    for domain in pairs(old_widget._domains) do
        if not self._domains[domain] then
            return true
        end
    end
    return false
end

---@param context BuildContext
---@return Localizations?
function Localizations.maybe_of(context)
    return Provider.maybe_of(context, LocalizationsClass) --[[@as Localizations?]]
end

---@param context BuildContext
---@return Localizations
function Localizations.of(context)
    return Provider.of(context, LocalizationsClass) --[[@as Localizations]]
end

---@param context BuildContext
---@return Localizations
function Localizations.read(context)
    return Provider.read(context, LocalizationsClass) --[[@as Localizations]]
end

---@type _MessageBinding
local missing_domain = { layers = {}, translate = bind({}) }

---@param domain   string
---@param default? MessageTranslator Used on a missing domain or key, after explicit literals.
---@return MessageTranslator
function Localizations:translator(domain, default)
    local delegate = self._domains[domain]
    if delegate then
        return delegate:translator(self.locale, default)
    end
    return translator_for(missing_domain, default)
end

---@param domain   string
---@param key      string
---@param args     MessageArguments?
---@param fallback string?
---@return string
function Localizations:translate(domain, key, args, fallback)
    return self:translator(domain)(key, args, fallback)
end

---@param locale Locale
---@param child  Widget
---@return Localizations
function Localizations:override(locale, child)
    local delegates = {}
    for _, delegate in pairs(self._domains) do
        delegates[#delegates + 1] = delegate
    end
    return Localizations({ locale = locale, delegates = delegates, names = self._names, child = child })
end

---@return table<string, string>
function Localizations:language_names()
    local names = {}
    for tag, name in pairs(self._names) do
        names[tag] = name
    end
    return names
end

M.Localizations = Localizations
M.LocalizationsDelegate = LocalizationsDelegate
return M
