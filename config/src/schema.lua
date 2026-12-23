-- Configuration schema descriptors, value normalization, and access policy guards.
-- Pure data layer: zero mpv and zero UI/Widget dependencies.

---@namespace elxosc
---@using elxosc
---@using elxosc.config

local std = require 'elxlibs.std'

local ipairs = ipairs
local math = math
local pairs = pairs
local pcall = pcall
local string = string
local tonumber = tonumber
local tostring = tostring
local type = type
local floor = math.floor
local format = string.format
local raise = std.raise

---@class mod.config.src.schema
local M = {}

---@alias config.ConfigValueType
--- | 'boolean'
--- | 'number'
--- | 'string'
--- | 'enum'
--- | 'color'

---@alias config.ConfigAccess
--- | 'public'
--- | 'owner'
--- | 'readonly'

---@alias config.ConfigLayer
--- | 'default'
--- | 'file'
--- | 'script_opts'
--- | 'user'
--- | 'transient'

---@alias config.ConfigPhase
--- | 'internal'
--- | 'ui'
--- | 'extension'

---@alias config.ConfigValue boolean | number | string

---@class config.ConfigDiagnostic
---@field level       'info' | 'warn' | 'error'
---@field code        string
---@field key?        string
---@field raw_key?    string
---@field layer?      ConfigLayer
---@field storage_id? string
---@field line?       integer
---@field message     string

---@type table<ConfigValueType, true>
M.VALUE_TYPES = { boolean = true, number = true, string = true, enum = true, color = true }

---@type table<ConfigAccess, true>
M.ACCESS_MODES = { public = true, owner = true, readonly = true }

---@type ConfigLayer[]
M.LAYERS = { 'default', 'file', 'script_opts', 'user', 'transient' }

---@type table<ConfigLayer, integer>
M.LAYER_PRIORITY = { default = 1, file = 2, script_opts = 3, user = 4, transient = 5 }

---@type table<ConfigLayer, true>
M.INIT_LAYERS = { default = true, file = true, script_opts = true }

---@type ConfigPhase[]
M.PHASES = { 'internal', 'ui', 'extension' }

---@type table<ConfigPhase, true>
M.PHASE_SET = { internal = true, ui = true, extension = true }

---@type table<string, true>
local PRIVILEGED_OWNER_ACTORS = { user_ui = true, host = true, core = true, command = true, reset = true }

---@param value number
---@return boolean
local function is_finite_number(value)
    return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

---@param text string
---@return string
local function trim(text)
    return (text:gsub('^%s+', ''):gsub('%s+$', ''))
end

---@param key any
---@return boolean
function M.is_valid_key(key)
    if type(key) ~= 'string' or key == '' then
        return false
    end
    if key:sub(1, 1) == '.' or key:sub(-1) == '.' or key:find('%.%.', 1) ~= nil then
        return false
    end
    if key:find('%s', 1) ~= nil then
        return false
    end
    for segment in key:gmatch('[^%.]+') do
        if not segment:match('^[a-z0-9][a-z0-9_%-]*$') then
            return false
        end
    end
    return true
end

---@param name any
---@return boolean
function M.is_valid_name(name)
    if type(name) ~= 'string' or name == '' then
        return false
    end
    return name:match('^[a-z0-9][a-z0-9_%-]*$') ~= nil
end

---@param namespace any
---@return boolean
function M.is_valid_namespace(namespace)
    if type(namespace) ~= 'string' then
        return false
    end
    if namespace == '' then
        return true
    end
    return M.is_valid_key(namespace)
end

---@param key string
---@return string namespace
---@return string name
function M.split_key(key)
    local dot_pos = key:match('^.*()%.') --[[@as integer?]]
    if dot_pos == nil then
        return '', key
    end
    return key:sub(1, dot_pos - 1), key:sub(dot_pos + 1)
end

---@param alias any
---@return boolean
function M.is_valid_alias(alias)
    if type(alias) ~= 'string' or alias == '' then
        return false
    end
    if alias:find('%s', 1) ~= nil or alias:find('=', 1, true) ~= nil or alias:find('#', 1, true) ~= nil then
        return false
    end
    return true
end

---@param channel number
---@return integer?
local function channel_to_byte(channel)
    if not is_finite_number(channel) or channel < 0 or channel > 1 then
        return nil
    end
    return floor(channel * 255 + 0.5)
end

---@param red   integer
---@param green integer
---@param blue  integer
---@param alpha integer?
---@return string
function M.format_color_rgba255(red, green, blue, alpha)
    if alpha == nil or alpha >= 255 then
        return format('#%02X%02X%02X', red, green, blue)
    end
    return format('#%02X%02X%02X%02X', red, green, blue, alpha)
end

---@param hex string
---@return integer? red
---@return integer? green
---@return integer? blue
---@return integer? alpha
function M.parse_color_rgba255(hex)
    if type(hex) ~= 'string' then
        return nil
    end
    local cleaned = trim(hex)
    if cleaned:sub(1, 1) == '#' then
        cleaned = cleaned:sub(2)
    end
    local length = #cleaned
    if length ~= 3 and length ~= 4 and length ~= 6 and length ~= 8 then
        return nil
    end
    if not cleaned:match('^%x+$') then
        return nil
    end
    if length == 3 or length == 4 then
        local red = tonumber(cleaned:sub(1, 1) .. cleaned:sub(1, 1), 16)
        local green = tonumber(cleaned:sub(2, 2) .. cleaned:sub(2, 2), 16)
        local blue = tonumber(cleaned:sub(3, 3) .. cleaned:sub(3, 3), 16)
        local alpha = length == 4 and tonumber(cleaned:sub(4, 4) .. cleaned:sub(4, 4), 16) or 255
        return red, green, blue, alpha
    end
    local red = tonumber(cleaned:sub(1, 2), 16)
    local green = tonumber(cleaned:sub(3, 4), 16)
    local blue = tonumber(cleaned:sub(5, 6), 16)
    local alpha = length == 8 and tonumber(cleaned:sub(7, 8), 16) or 255
    return red, green, blue, alpha
end

---@param value any
---@return string? normalized
---@return string? err
function M.normalize_color(value)
    local value_type = type(value)
    if value_type == 'string' then
        local red, green, blue, alpha = M.parse_color_rgba255(value)
        if red == nil or green == nil or blue == nil then
            return nil, format("invalid color '%s'", value)
        end
        return M.format_color_rgba255(red, green, blue, alpha), nil
    end
    if value_type == 'table' then
        local red = channel_to_byte(value.r)
        local green = channel_to_byte(value.g)
        local blue = channel_to_byte(value.b)
        local alpha = value.a == nil and 255 or channel_to_byte(value.a)
        if red == nil or green == nil or blue == nil or alpha == nil then
            return nil, 'color table must have finite 0..1 r, g, b (and optional a) fields'
        end
        return M.format_color_rgba255(red, green, blue, alpha), nil
    end
    return nil, format('expected color string or RGBA table, got %s', value_type)
end

---@param value    any
---@param active   table<table, true>
---@param allow_fn boolean
---@return any
local function copy_meta_value(value, active, allow_fn)
    local value_type = type(value)
    if value == nil or value_type == 'string' or value_type == 'boolean' then
        return value
    end
    if value_type == 'number' then
        if not is_finite_number(value) then
            raise(std.ValueError('config meta numbers must be finite'))
        end
        return value
    end
    if value_type == 'function' then
        if allow_fn then
            return value
        end
        raise(std.TypeError('config meta functions are only allowed on visible_when'))
    end
    if value_type ~= 'table' then
        raise(std.TypeError('config meta values must be plain data'))
    end
    if active[value] then
        raise(std.ValueError('config meta must not contain cycles'))
    end
    active[value] = true
    local copy = {}
    for entry_key, entry_value in pairs(value) do
        local key_type = type(entry_key)
        if key_type ~= 'string' and key_type ~= 'number' then
            active[value] = nil
            raise(std.TypeError('config meta keys must be strings or numbers'))
        end
        copy[entry_key] = copy_meta_value(entry_value, active, entry_key == 'visible_when')
    end
    active[value] = nil
    return copy
end

---@param meta config._ConfigMetaFields?
---@return config._ConfigMetaFields?
function M.copy_meta(meta)
    if meta == nil then
        return nil
    end
    if type(meta) ~= 'table' then
        raise(std.TypeError('config item meta must be a table'))
    end
    return copy_meta_value(meta, {}, false) --[[@as config._ConfigMetaFields]]
end

---@param raw any
---@return boolean? parsed
local function parse_boolean_string(raw)
    if type(raw) ~= 'string' then
        return nil
    end
    local lowered = trim(raw):lower()
    if lowered == 'yes' or lowered == 'true' or lowered == '1' then
        return true
    end
    if lowered == 'no' or lowered == 'false' or lowered == '0' then
        return false
    end
    return nil
end

---@class config._ConfigBuiltinMetaFields
---@field group_id?            string
---@field locale_domain?       string
---@field label_key?           string
---@field description_key?     string
---@field group_key?           string
---@field choice_keys?         table<any, string>
---@field key?                 string
---@field label?               string
---@field description?         string
---@field group?               string
---@field order?               number
---@field control?             string
---@field unit?                string
---@field restart_required?    boolean
---@field visible_when?        config._VisibleWhen
---@field choice_labels?       table<any, string>
---@field choice_descriptions? table<any, string>
---@field presets?             ConfigValue[]
---@field extra?               table<string, any>

---@class config._ConfigMetaFields: config._ConfigBuiltinMetaFields
---@field [string] any

---@class config._ConfigItemOptions
---@field key?         string
---@field namespace?   string
---@field name?        string
---@field type         ConfigValueType
---@field default      any
---@field owner?       string
---@field access?      ConfigAccess
---@field alias?       string
---@field aliases?     string[]
---@field storage?     string
---@field integer?     boolean
---@field min?         number
---@field max?         number
---@field step?        number
---@field allow_empty? boolean
---@field max_length?  integer
---@field pattern?     string
---@field choices?     ConfigValue[]
---@field validate?    fun(value: ConfigValue): boolean, string?
---@field coerce?      fun(raw: any): any, string?
---@field meta?        config._ConfigMetaFields

---@class config.ConfigItem: std.object
---@field key                 string
---@field namespace           string
---@field name                string
---@field type                ConfigValueType
---@field default             ConfigValue
---@field owner               string
---@field access              ConfigAccess
---@field alias               string?
---@field aliases             string[]
---@field storage             string?
---@field integer             boolean
---@field min                 number?
---@field max                 number?
---@field step                number?
---@field allow_empty         boolean
---@field max_length          integer?
---@field pattern             string?
---@field validate_fn         (fun(value: ConfigValue): boolean, string?)?
---@field coerce_fn           (fun(raw: any): any, string?)?
---@field private _aliases    string[]
---@field private _choices    ConfigValue[]?
---@field private _choice_set table<ConfigValue, true>?
---@field private _meta       config._ConfigMetaFields?
---@overload fun(options: _ConfigItemOptions): self
local ConfigItem = std.class.new('ConfigItem')

---@param options _ConfigItemOptions
function ConfigItem:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('ConfigItem expects an options table'))
    end
    ---@type string
    local canonical_key
    ---@type string
    local namespace
    ---@type string
    local name
    if options.namespace ~= nil or options.name ~= nil then
        if not M.is_valid_name(options.name) then
            raise(std.ValueError(format("invalid config name '%s'", tostring(options.name))))
        end
        local ns = options.namespace ~= nil and options.namespace or ''
        if not M.is_valid_namespace(ns) then
            raise(std.ValueError(format("invalid config namespace '%s'", tostring(ns))))
        end
        local derived = ns == '' and options.name or (ns .. '.' .. options.name)
        if options.key ~= nil and options.key ~= derived then
            raise(
                std.ValueError(
                    format(
                        "config key '%s' does not match namespace '%s' and name '%s'", tostring(options.key), ns,
                        options.name
                    )
                )
            )
        end
        canonical_key = derived
        namespace = ns
        name = options.name
    else
        if not M.is_valid_key(options.key) then
            raise(std.ValueError(format("invalid config key '%s'", tostring(options.key))))
        end
        local raw_key = options.key --[[@as string]]
        canonical_key = raw_key
        namespace, name = M.split_key(raw_key)
    end
    if not M.VALUE_TYPES[options.type] then
        raise(std.ValueError(format("unsupported config type '%s'", tostring(options.type))))
    end
    local owner = options.owner ~= nil and options.owner or 'core'
    if type(owner) ~= 'string' or owner == '' then
        raise(std.ValueError('config item owner must be a non-empty string'))
    end
    local access = options.access ~= nil and options.access or 'public'
    if not M.ACCESS_MODES[access] then
        raise(std.ValueError(format("unsupported config access mode '%s'", tostring(access))))
    end
    local storage = options.storage
    if storage ~= nil then
        if type(storage) ~= 'string' or storage == '' then
            raise(std.ValueError('config item storage must be a non-empty string'))
        end
    end

    local aliases = {}
    local seen_aliases = {}
    if options.alias ~= nil then
        if not M.is_valid_alias(options.alias) then
            raise(std.ValueError(format("invalid config alias '%s'", tostring(options.alias))))
        end
        if options.alias == canonical_key then
            raise(std.ValueError(format("config alias '%s' cannot equal canonical key", options.alias)))
        end
        aliases[#aliases + 1] = options.alias
        seen_aliases[options.alias] = true
    end
    if options.aliases ~= nil then
        if type(options.aliases) ~= 'table' then
            raise(std.TypeError('config item aliases must be an array of strings'))
        end
        for _, entry in ipairs(options.aliases) do
            if not M.is_valid_alias(entry) then
                raise(std.ValueError(format("invalid config alias '%s'", tostring(entry))))
            end
            if entry == canonical_key then
                raise(std.ValueError(format("config alias '%s' cannot equal canonical key", entry)))
            end
            if not seen_aliases[entry] then
                aliases[#aliases + 1] = entry
                seen_aliases[entry] = true
            end
        end
    end

    if options.validate ~= nil and type(options.validate) ~= 'function' then
        raise(std.TypeError('config item validate must be a function'))
    end
    if options.coerce ~= nil and type(options.coerce) ~= 'function' then
        raise(std.TypeError('config item coerce must be a function'))
    end

    self.key = canonical_key
    self.namespace = namespace
    self.name = name
    self.type = options.type
    self.owner = owner
    self.access = access
    self.alias = aliases[1]
    self.aliases = aliases
    self._aliases = aliases
    self.storage = storage
    self.validate_fn = options.validate
    self.coerce_fn = options.coerce
    self.integer = options.integer == true
    self.allow_empty = options.allow_empty ~= false
    self.min = nil
    self.max = nil
    self.step = nil
    self.max_length = nil
    self.pattern = nil
    self._choices = nil
    self._choice_set = nil

    if options.type == 'number' then
        if options.min ~= nil then
            if not is_finite_number(options.min) then
                raise(std.ValueError('config number min must be a finite number'))
            end
            self.min = options.min
        end
        if options.max ~= nil then
            if not is_finite_number(options.max) then
                raise(std.ValueError('config number max must be a finite number'))
            end
            self.max = options.max
        end
        if self.min ~= nil and self.max ~= nil and self.min > self.max then
            raise(std.ValueError('config number min must be <= max'))
        end
        if options.step ~= nil then
            if not is_finite_number(options.step) or options.step <= 0 then
                raise(std.ValueError('config number step must be a positive finite number'))
            end
            self.step = options.step
        end
    elseif options.type == 'string' then
        if options.max_length ~= nil then
            if not is_finite_number(options.max_length) or options.max_length < 0
                or floor(options.max_length) ~= options.max_length then
                raise(std.ValueError('config string max_length must be a non-negative integer'))
            end
            self.max_length = options.max_length
        end
        if options.pattern ~= nil then
            if type(options.pattern) ~= 'string' then
                raise(std.TypeError('config string pattern must be a string'))
            end
            self.pattern = options.pattern
        end
    elseif options.type == 'enum' then
        if type(options.choices) ~= 'table' or #options.choices == 0 then
            raise(std.ValueError('config enum choices must be a non-empty array'))
        end
        local choices = {}
        local choice_set = {}
        for _, choice in ipairs(options.choices) do
            local choice_type = type(choice)
            if choice_type ~= 'string' and choice_type ~= 'number' and choice_type ~= 'boolean' then
                raise(std.TypeError('config enum choices must be scalar values'))
            end
            if choice_type == 'number' and not is_finite_number(choice) then
                raise(std.ValueError('config enum number choices must be finite'))
            end
            if choice_set[choice] then
                raise(std.ValueError(format("duplicate config enum choice '%s'", tostring(choice))))
            end
            choice_set[choice] = true
            choices[#choices + 1] = choice
        end
        self._choices = choices
        self._choice_set = choice_set
    end

    self._meta = M.copy_meta(options.meta)

    if options.default == nil then
        raise(std.ValueError(format("config item '%s' requires a non-nil default", self.key)))
    end
    local ok, normalized = self:validate(options.default, false)
    if not ok then
        raise(std.ValueError(format("invalid default for config item '%s': %s", self.key, tostring(normalized))))
    end
    self.default = normalized
end

---@param raw_value   any
---@param from_string boolean?
---@return boolean ok
---@return any normalized_or_error
function ConfigItem:validate(raw_value, from_string)
    local candidate = raw_value
    if self.coerce_fn ~= nil then
        local ok, coerced, coerce_err = pcall(self.coerce_fn, candidate)
        if not ok then
            return false, tostring(coerced)
        end
        if coerce_err ~= nil then
            return false, tostring(coerce_err)
        end
        candidate = coerced
    end

    local normalized
    if self.type == 'boolean' then
        if type(candidate) == 'boolean' then
            normalized = candidate
        elseif from_string and type(candidate) == 'string' then
            local parsed = parse_boolean_string(candidate)
            if parsed == nil then
                return false, format("invalid boolean '%s'", candidate)
            end
            normalized = parsed
        else
            return false, format('expected boolean, got %s', type(candidate))
        end
    elseif self.type == 'number' then
        if type(candidate) == 'number' then
            normalized = candidate
        elseif from_string and type(candidate) == 'string' then
            local parsed = tonumber(trim(candidate))
            if parsed == nil then
                return false, format("invalid number '%s'", candidate)
            end
            normalized = parsed
        else
            return false, format('expected number, got %s', type(candidate))
        end
        if not is_finite_number(normalized) then
            return false, 'number must be finite'
        end
        if self.integer and floor(normalized) ~= normalized then
            return false, format('expected integer, got %s', tostring(normalized))
        end
        if self.min ~= nil and normalized < self.min then
            return false, format('value %s is below minimum %s', tostring(normalized), tostring(self.min))
        end
        if self.max ~= nil and normalized > self.max then
            return false, format('value %s exceeds maximum %s', tostring(normalized), tostring(self.max))
        end
    elseif self.type == 'string' then
        if type(candidate) ~= 'string' then
            return false, format('expected string, got %s', type(candidate))
        end
        if not self.allow_empty and candidate == '' then
            return false, 'string must not be empty'
        end
        if self.max_length ~= nil and #candidate > self.max_length then
            return false, format('string length %d exceeds max_length %d', #candidate, self.max_length)
        end
        if self.pattern ~= nil and candidate:find(self.pattern) == nil then
            return false, format("string does not match pattern '%s'", self.pattern)
        end
        normalized = candidate
    elseif self.type == 'enum' then
        local choice_set = self._choice_set
        if choice_set and choice_set[candidate] then
            normalized = candidate
        elseif from_string and type(candidate) == 'string' and self._choices then
            local trimmed = trim(candidate)
            for _, choice in ipairs(self._choices) do
                if tostring(choice) == trimmed then
                    normalized = choice
                    break
                end
            end
            if normalized == nil then
                return false, format("invalid enum value '%s'", candidate)
            end
        else
            return false, format("invalid enum value '%s'", tostring(candidate))
        end
    elseif self.type == 'color' then
        local hex, err = M.normalize_color(candidate)
        if hex == nil then
            return false, err
        end
        normalized = hex
    else
        return false, format("unsupported config type '%s'", tostring(self.type))
    end

    if self.validate_fn ~= nil then
        local ok, valid, err = pcall(self.validate_fn, normalized)
        if not ok then
            return false, tostring(valid)
        end
        if not valid then
            return false, err ~= nil and tostring(err) or 'custom validation failed'
        end
    end

    return true, normalized
end

---@param value ConfigValue
---@return string
function ConfigItem:format_value(value)
    if self.type == 'boolean' then
        return value and 'yes' or 'no'
    end
    return tostring(value)
end

---@return string[]
function ConfigItem:get_aliases()
    local copy = {}
    for index, alias in ipairs(self._aliases) do
        copy[index] = alias
    end
    return copy
end

---@return ConfigValue[]?
function ConfigItem:get_choices()
    if self._choices == nil then
        return nil
    end
    local copy = {}
    for index, choice in ipairs(self._choices) do
        copy[index] = choice
    end
    return copy
end

---@return config._ConfigMetaFields?
function ConfigItem:get_meta()
    return M.copy_meta(self._meta)
end

--- Single access policy guard shared by store mutations and Define facade.
---@param item  ConfigItem
---@param actor string?
---@param layer ConfigLayer
---@return boolean allowed
---@return string? reason
function M.can_write(item, actor, layer)
    if not std.isinstance(item, ConfigItem) then
        raise(std.TypeError('can_write expects a ConfigItem'))
    end
    if not M.LAYER_PRIORITY[layer] then
        return false, format("unknown config layer '%s'", tostring(layer))
    end
    if M.INIT_LAYERS[layer] then
        return true, nil
    end
    if item.access == 'readonly' then
        return false, format("config item '%s' is readonly", item.key)
    end
    if item.access == 'owner' then
        local caller = actor or 'core'
        if caller == item.owner or PRIVILEGED_OWNER_ACTORS[caller] then
            return true, nil
        end
        return false,
            format("config item '%s' is restricted to owner '%s' (actor '%s')", item.key, item.owner, tostring(caller))
    end
    return true, nil
end

M.ConfigItem = ConfigItem

return M
