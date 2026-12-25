-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Initialization-only Widget composition.
--
-- A SlotWrap is a declaration in the input Widget description.  The
-- CompositionAssembler resolves it into a fresh Widget description before the
-- tree is mounted.  SlotWrap must therefore never become part of the mounted
-- runtime tree in the production Define path.

---@namespace elxosc
---@using elxosc
---@using elxosc.define

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local widget_mod = require 'src.widgets.framework'
local builder_mod = require 'define.src.builder'
local modules_mod = require 'define.src.modules'
local order = require 'define.src.order'
local framework_builder_mod = require 'src.widgets.builder'

local type = type
local rawget = rawget
local rawset = rawset
local pairs = pairs
local ipairs = ipairs
local string = string
local next = next
local table = table
local tostring = tostring
local pcall = pcall
local setmetatable = setmetatable
local set_raw_metatable = debug.setmetatable
local getmetatable = debug.getmetatable
local Widget = widget_mod.Widget
local StatelessWidget = widget_mod.StatelessWidget
local raise = std.raise

---@class mod.define.src.slot
local M = {}

---@alias define.SlotOperation
--- | 'replace'
--- | 'set'
--- | 'append'

---@alias define.SlotPosition
--- | 'first'
--- | 'last'
--- | table<string, string>

---@param value any
local function copy_value(value)
    if type(value) ~= 'table' or std.kindof(value) ~= nil or dataclass.isclass(rawget(value, '__class')) then
        return value
    end
    local result = {}
    for key, nested in pairs(value) do
        result[key] = copy_value(nested)
    end
    return result
end

---@param value string
local function is_operation(value)
    return value == 'replace' or value == 'set' or value == 'append'
end

---@class define.SpecOptions
---@field group?   string
---@field extra?   table
---@field op       SlotOperation?
---@field pos      SlotPosition?
---@field priority number?
---@field name     string?
---@field key      any?
---@field [string] any

---@class define.SlotSpecOptions
---@field groups?            string[]
---@field default_group?     string
---@field anchors?           table<integer, string>
---@field require_name?      boolean
---@field forwards_children? boolean
---@field empty_widget?      Widget
---@field entry_builder?     fun(entries: SlotEntries, opts: SpecOptions): Widget?
---@field normalize_options? fun(extra: table): table
---@field id                 string
---@field allow              SlotOperation[] | table<SlotOperation, boolean>?
---@field default_op         SlotOperation?
---@field default_opts       SpecOptions?
---@field default_value      Widget | Widget[]?
---@field builder?           SlotBuilder
---@field append_limit       integer?
---@field validate?          fun(value: Widget, opts: SpecOptions, contribution: Contribution): boolean | string

---@class define.SlotSpec: std.object
---@field groups             string[]
---@field default_group      string
---@field anchors            table<integer, string>
---@field require_name       boolean
---@field forwards_children  boolean
---@field empty_widget?      Widget
---@field entry_builder?     fun(entries: SlotEntries, opts: SpecOptions): Widget?
---@field normalize_options? fun(extra: table): table
---@field id                 string
---@field allow              table<SlotOperation, true>
---@field default_op         SlotOperation?
---@field default_opts       SpecOptions
---@field default_value      Widget | Widget[]?
---@field builder            SlotBuilder
---@field append_limit       integer?
---@field validate?          fun(value: Widget, opts: SpecOptions, contribution: Contribution): boolean | string
---@overload fun(options: SlotSpecOptions): self
local SlotSpec = std.class.new('SlotSpec')

---@param source table?
local function copy_table(source)
    if source == nil then
        return {}
    end
    local result = {}
    for key, value in pairs(source) do
        result[key] = copy_value(value)
    end
    return result
end

---@param allow      table<SlotOperation, boolean> | SlotOperation[]?
---@param default_op SlotOperation?
local function normalize_allow(allow, default_op)
    local result = {}
    if type(allow) == 'table' then
        for key, value in pairs(allow) do
            if type(key) == 'number' then
                if type(value) ~= 'string' then
                    raise(std.TypeError('SlotSpec.allow entries must be operation names'))
                end
                if not is_operation(value) then
                    raise(std.ValueError(string.format("unknown Slot operation '%s'", value)))
                end
                result[value] = true
            elseif value then
                if type(key) ~= 'string' then
                    raise(std.TypeError('SlotSpec.allow keys must be operation names'))
                end
                if not is_operation(key) then
                    raise(std.ValueError(string.format("unknown Slot operation '%s'", key)))
                end
                result[key] = true
            end
        end
    elseif allow ~= nil then
        raise(std.TypeError('SlotSpec.allow must be an array or operation set'))
    end
    if next(result) == nil and default_op ~= nil then
        result[default_op] = true
    end
    return result
end

---@param options SlotSpecOptions
function SlotSpec:__init(options)
    options = options or {}
    if type(options.id) ~= 'string' or options.id == '' then
        raise(std.ValueError('SlotSpec.id must be a non-empty string'))
    end
    if options.builder ~= nil then
        framework_builder_mod.validate_callback(options.builder, 'SlotSpec.builder')
    end
    if options.append_limit ~= nil
        and (type(options.append_limit) ~= 'number' or options.append_limit < 0 or options.append_limit % 1 ~= 0) then
        raise(std.ValueError('SlotSpec.append_limit must be a non-negative integer'))
    end

    self.id = options.id
    if options.default_op ~= nil and not is_operation(options.default_op) then
        raise(std.ValueError(string.format("unknown Slot operation '%s'", tostring(options.default_op))))
    end
    self.allow = normalize_allow(options.allow, options.default_op)
    if options.entry_builder ~= nil then
        framework_builder_mod.validate_callback(options.entry_builder, 'SlotSpec.entry_builder')
        if options.builder or not self.allow.append or self.allow.set or self.allow.replace then
            raise(std.ValueError('entry_builder requires an append-only Slot without builder'))
        end
    end
    for _, key in ipairs({ 'validate', 'normalize_options' }) do
        if options[key] ~= nil then
            framework_builder_mod.validate_callback(options[key], 'SlotSpec.' .. key)
        end
    end
    if options.empty_widget ~= nil and not std.isinstance(options.empty_widget, Widget) then
        raise(std.TypeError('SlotSpec.empty_widget must be a Widget'))
    end
    self.groups, self.default_group, self.anchors = order.layout(options)
    self.entry_builder = options.entry_builder
    self.normalize_options = options.normalize_options
    self.empty_widget = options.empty_widget
    self.require_name = options.require_name == true
    self.forwards_children = options.forwards_children == true or not (options.builder or options.entry_builder)
    self.default_op = options.default_op
    if self.default_op ~= nil and not self.allow[self.default_op] then
        raise(std.ValueError(string.format("SlotSpec.default_op '%s' is not allowed", self.default_op)))
    end
    if self.default_op == nil then
        local only
        for operation in pairs(self.allow) do
            if only ~= nil then
                only = false
                break
            end
            only = operation
        end
        if type(only) == 'string' then
            self.default_op = only
        end
    end
    self.default_opts = copy_table(options.default_opts)
    self.default_value = copy_value(options.default_value)
    self.builder = options.builder
        or function (value)
            return value --[[@as Widget?]]
        end
    self.append_limit = options.append_limit
    if rawget(options, 'identity') ~= nil then
        raise(std.ValueError('SlotSpec.identity was removed; supply name when binding'))
    end
    self.validate = options.validate
end

---@param operation SlotOperation
---@return boolean
function SlotSpec:allows(operation)
    return self.allow[operation] == true
end

---@param value Widget | Widget[]?
---@param opts  SpecOptions?
---@return Widget?
function SlotSpec:build(value, opts)
    return builder_mod.call_slot(self.builder, value, opts, string.format("SlotSpec '%s' builder", self.id))
end

---@class define.SlotWrap: StatelessWidget
---@field spec          SlotSpec
---@field default_value Widget | Widget[]?
---@overload fun(spec: SlotSpec, default_value: (Widget | Widget[])?): self
local SlotWrap = std.class.new('SlotWrap', StatelessWidget)

---@param spec          SlotSpec
---@param default_value Widget | Widget[]?
function SlotWrap:__init(spec, default_value)
    if not std.isinstance(spec, SlotSpec) then
        raise(std.TypeError('SlotWrap.spec must be a SlotSpec'))
    end
    self.key = nil
    self.spec = spec
    self.default_value = default_value == nil and copy_value(spec.default_value) or copy_value(default_value)
end

function SlotWrap:child_widgets()
    local value = self.default_value
    if value == nil then
        return {}
    end
    if std.isinstance(value, Widget) then
        return { value }
    end
    if type(value) ~= 'table' then
        return {}
    end
    local children = {}
    for _, child in ipairs(value) do
        if child ~= nil then
            children[#children + 1] = child
        end
    end
    return children
end

function SlotWrap:build()
    return self.spec:build(self.default_value)
end

---@class define.Contribution: std.object
---@field slot_id        string
---@field widget         Widget?
---@field targets        BindingTarget[]?
---@field op             SlotOperation?
---@field opts           SpecOptions
---@field scope_id       string
---@field sequence       integer
---@field scope_sequence integer
---@overload fun(
---     slot_id: string,
---     widget: Widget?,
---     op: SlotOperation?,
---     opts: SpecOptions?,
---     scope_id: string,
---     sequence: integer,
---     scope_sequence: integer,
---     targets?: BindingTarget[]
--- ): self
local Contribution = std.class.new('Contribution')

---@param slot_id        string
---@param widget         Widget?
---@param op             SlotOperation?
---@param opts           SpecOptions?
---@param scope_id       string
---@param sequence       integer
---@param scope_sequence integer
---@param targets?       BindingTarget[]
function Contribution:__init(slot_id, widget, op, opts, scope_id, sequence, scope_sequence, targets)
    if type(slot_id) ~= 'string' or slot_id == '' then
        raise(std.ValueError('Contribution.slot_id must be a non-empty string'))
    end
    if targets then
        if widget ~= nil or op ~= 'append' or #targets == 0 then
            raise(std.ValueError('invalid deferred contribution'))
        end
        self.targets = copy_value(targets)
    elseif not std.isinstance(widget, Widget) then
        raise(std.TypeError('Contribution.widget must be a Widget'))
    end
    if op ~= nil and op ~= 'replace' and op ~= 'set' and op ~= 'append' then
        raise(std.ValueError(string.format("unknown Slot operation '%s'", tostring(op))))
    end
    self.slot_id = slot_id
    self.widget = widget
    self.op = op
    self.opts = copy_table(opts)
    self.scope_id = scope_id or '<anonymous>'
    self.sequence = sequence
    self.scope_sequence = scope_sequence
end

---@return Contribution
function Contribution:copy()
    return Contribution(
        self.slot_id, self.widget, self.op, self.opts, self.scope_id, self.sequence, self.scope_sequence, self.targets
    )
end

---@class define.ContributionRegistry: std.object
---@field _entries         Contribution[]
---@field _scope_sequences table<string, integer>
---@field _next_sequence   integer
---@field _sealed          boolean
---@field _snapshot        Contribution[]?
---@overload fun(): self
local ContributionRegistry = std.class.new('ContributionRegistry')

function ContributionRegistry:__init()
    self._entries = {}
    self._scope_sequences = {}
    self._next_sequence = 0
    self._sealed = false
    self._snapshot = nil
end

---@return ContributionRegistry
function ContributionRegistry:fork()
    local child = ContributionRegistry()
    child._next_sequence = self._next_sequence
    for scope_id, sequence in pairs(self._scope_sequences) do
        child._scope_sequences[scope_id] = sequence
    end
    for _, contribution in ipairs(self._entries) do
        child._entries[#child._entries + 1] = contribution:copy()
    end
    return child
end

---@param transaction ContributionRegistry
function ContributionRegistry:commit_from(transaction)
    if self._sealed then
        raise(std.RuntimeError('contributions are sealed'))
    end
    for index = #self._entries + 1, #transaction._entries do
        local contribution = transaction._entries[index]
        self._entries[#self._entries + 1] = contribution:copy()
    end
    self._next_sequence = transaction._next_sequence
    for scope_id, sequence in pairs(transaction._scope_sequences) do
        self._scope_sequences[scope_id] = sequence
    end
end

---@param scope_id string
function ContributionRegistry:remove_scope(scope_id)
    if self._sealed then
        raise(std.RuntimeError('contributions are sealed'))
    end
    local kept = {}
    for _, contribution in ipairs(self._entries) do
        if contribution.scope_id ~= scope_id then
            kept[#kept + 1] = contribution
        end
    end
    self._entries = kept
end

---@param scope_id string
function ContributionRegistry:clear_scope(scope_id)
    self:remove_scope(scope_id)
end

---@param slot_id  string
---@param widget   Widget?
---@param opts     SpecOptions?
---@param scope_id string?
---@param targets? BindingTarget[]
---@return Contribution
function ContributionRegistry:add(slot_id, widget, opts, scope_id, targets)
    if self._sealed then
        raise(std.RuntimeError('contributions are sealed'))
    end
    if type(slot_id) ~= 'string' or slot_id == '' then
        raise(std.ValueError('bind slot id must be a non-empty string'))
    end
    if not targets and not std.isinstance(widget, Widget) then
        raise(std.TypeError('bind value must be a Widget'))
    end
    if opts ~= nil and type(opts) ~= 'table' then
        raise(std.TypeError('bind opts must be a table'))
    end
    if opts and opts.priority ~= nil and (type(opts.priority) ~= 'number' or not (math.abs(opts.priority) < math.huge)) then
        raise(std.ValueError('bind priority must be finite'))
    end
    ---@type SlotOperation?
    local operation = opts and opts.op
    if operation ~= nil and operation ~= 'replace' and operation ~= 'set' and operation ~= 'append' then
        raise(std.ValueError(string.format("unknown Slot operation '%s'", tostring(operation))))
    end
    local owner = scope_id or '<anonymous>'
    if opts and opts.name ~= nil then
        local id = modules_mod.qualify(owner, opts.name)
        for _, existing in ipairs(self._entries) do
            if existing.scope_id == owner and existing.opts.name == opts.name then
                raise(std.ValueError('duplicate contribution: ' .. id))
            end
        end
    end
    local scope_sequence = (self._scope_sequences[owner] or 0) + 1
    local contribution = Contribution(
        slot_id, widget, operation, opts, owner, self._next_sequence + 1, scope_sequence, targets
    )
    self._scope_sequences[owner] = scope_sequence
    self._next_sequence = self._next_sequence + 1
    self._entries[#self._entries + 1] = contribution
    return contribution
end

---@return Contribution[]
function ContributionRegistry:snapshot()
    local source = self._snapshot or self._entries
    local result = {}
    for _, contribution in ipairs(source) do
        result[#result + 1] = contribution:copy()
    end
    return result
end

--- Restore registration order without moving pre-existing contributions.
---@param ranks  table<string, integer>
---@param offset integer
function ContributionRegistry:order_scopes(ranks, offset)
    if self._sealed then
        raise(std.RuntimeError('contributions are sealed'))
    end
    local entries = self._entries
    local queued = {}
    for index = offset + 1, #entries do
        queued[#queued + 1] = entries[index]
    end
    table.sort(queued, function (left, right)
        if left.scope_id == right.scope_id then
            return left.scope_sequence < right.scope_sequence
        end
        return ranks[left.scope_id] < ranks[right.scope_id]
    end)
    for index, entry in ipairs(queued) do
        entries[offset + index] = entry
        entry.sequence = self._next_sequence - #queued + index
    end
end

---@return Contribution[]
function ContributionRegistry:seal()
    if not self._sealed then
        self._sealed = true
        self._snapshot = self:snapshot()
    end
    return self:snapshot()
end

---@return boolean
function ContributionRegistry:is_sealed()
    return self._sealed
end

---@return Contribution[]
function ContributionRegistry:entries()
    return self:snapshot()
end

---@param slot_id string
---@return Contribution[]
function ContributionRegistry:get(slot_id)
    local result = {}
    for _, contribution in ipairs(self._entries) do
        if contribution.slot_id == slot_id then
            result[#result + 1] = contribution
        end
    end
    return result
end

---@return Contribution[]
function ContributionRegistry:entries_for_scope(scope_id)
    local result = {}
    for _, contribution in ipairs(self._entries) do
        if contribution.scope_id == scope_id then
            result[#result + 1] = contribution
        end
    end
    return result
end

---@class define._CompositionAssemblerDiagnostic
---@field path?    string
---@field level    string
---@field slot_id  string
---@field message  string
---@field scope_id string?
---@field sequence int?
---@field name?    string

---@class define.TargetSite
---@field path?     string
---@field wrap?     SlotWrap
---@field spec      SlotSpec
---@field owner?    string
---@field excluded? string

---@class define.AssemblyOptions
---@field session?    DefineSession
---@field on_warning? fun(diagnostic: _CompositionAssemblerDiagnostic)

---@class define._CompositionAssemblerContribution
---@field local_name?  string
---@field widget       Widget
---@field opts         SpecOptions
---@field operation    SlotOperation
---@field contribution Contribution

---@class define.CompositionAssembler: std.object
---@field contributions           Contribution[]
---@field diagnostics             _CompositionAssemblerDiagnostic[]
---@field on_warning              fun(diagnostic: _CompositionAssemblerDiagnostic)?
---@field _used                   table<Contribution, true>
---@field private _session        DefineSession?
---@field private _selected       boolean
---@field private _prevalidated   table<Contribution, { spec: SlotSpec, opts: SpecOptions }>
---@field private _destinations   table<Contribution, SlotWrap>
---@field private _plans          table<SlotWrap, _SlotPlan>
---@field private _active         table<Widget, boolean>
---@overload fun(
---     contributions: Contribution[]?,
---     options: AssemblyOptions?
--- ): self
local CompositionAssembler = std.class.new('CompositionAssembler')

---@param widget Widget
---@return table
local function widget_data(widget)
    return (rawget(
        widget, --[[@as table]]
        '__dict'
    ) or widget) --[[@as table]]
end

---@param widget Widget
---@return Widget
local function widget_copy(widget)
    -- Snapshot initialized data. __new also runs __init and cannot clone a
    -- description with required arguments or constructor side effects.
    -- Copy the raw instance shell as well as any dict backing; direct storage
    -- keeps its business fields on that shell. Class and callback identity stay.
    local clone = {}
    for key, value in next, widget --[[@as table]]
    do
        clone[key] = copy_value(value)
    end
    set_raw_metatable(clone, getmetatable(widget))
    return clone --[[@as Widget]]
end

local removed = {}

local function copy_child_value(value, replacements)
    local replacement = replacements[value]
    if replacement == removed then
        return nil
    elseif replacement then
        return replacement
    end
    if type(value) ~= 'table' or std.kindof(value) ~= nil or dataclass.isclass(rawget(value, '__class')) then
        return value
    end
    local length = #value
    local count = 0
    for index = 1, length do
        local child = replacements[value[index]] or value[index]
        if child ~= removed then
            count = count + 1
            value[count] = child
        end
    end
    for index = count + 1, length do
        value[index] = nil
    end
    for key, child in pairs(value) do
        if replacements[child] == removed then
            value[key] = nil
        elseif replacements[child] then
            value[key] = replacements[child]
        end
    end
    return value
end

local function merge_options(defaults, supplied)
    local result = copy_table(defaults)
    for key, value in pairs(supplied or {}) do
        result[key] = copy_value(value)
    end
    return result
end

---@param contributions Contribution[]
---@param options       AssemblyOptions?
function CompositionAssembler:__init(contributions, options)
    options = options or {}
    self.contributions = contributions or {}
    self.diagnostics = {}
    self.on_warning = options.on_warning
    self._session = options.session
    self._selected = false
    self._destinations = {}
    self._prevalidated = {}
    self._plans = {}
    self._active = {}
    self._used = {}
end

---@param slot_id      string
---@param message      string
---@param contribution Contribution?
---@param path?        string
---@param owner?       string
function CompositionAssembler:_warn(slot_id, message, contribution, path, owner)
    local diagnostic = {
        level = 'warning',
        slot_id = slot_id,
        message = message,
        scope_id = contribution and contribution.scope_id or owner,
        path = path,
        name = contribution and contribution.opts.name or nil,
        sequence = contribution and contribution.sequence or nil
    } --[[@as _CompositionAssemblerDiagnostic]]
    self.diagnostics[#self.diagnostics + 1] = diagnostic
    if self.on_warning then
        self.on_warning(diagnostic)
    end
end

--- Public extension locations need both a declaration and a matching owner.
---@param session DefineSession
---@param target  BindingTarget
---@param site    TargetSite?
---@return string? reason
local function excluded(session, target, site)
    if not site then
        return 'target unreachable'
    end
    if site.excluded then
        return site.excluded
    end
    local owner, name = modules_mod.split_name(target.slot)
    if site.spec.id ~= target.slot or owner ~= site.owner then
        return 'target owner mismatch'
    end
    local major = 1
    if owner and name then
        local declared = session:declared(owner)
        if not declared or not declared.provides.slots[name] or session:failure_reason(owner) then
            return 'target not published'
        end
        major = declared.provides.slots[name]
    end
    if major ~= target.slot_version then
        return 'slot version mismatch'
    end
end

---@param spec         SlotSpec
---@param contribution Contribution
---@return SpecOptions? options
---@return string? reason
function CompositionAssembler:_prepare_options(spec, contribution)
    local opts = merge_options(spec.default_opts, contribution.opts)
    opts.op = nil
    local append = contribution.op == 'append' or (contribution.op == nil and spec.default_op == 'append')
    if append and contribution.opts.key ~= nil then
        return nil, 'callers cannot set append identity/key'
    end
    if opts.priority ~= nil and (type(opts.priority) ~= 'number' or not (math.abs(opts.priority) < math.huge)) then
        return nil, 'append priority must be numeric'
    end
    local name = contribution.opts.name
    if spec.require_name and not name then
        return nil, 'named contribution required'
    end
    if append and opts.group ~= nil then
        local found = false
        for _, group in ipairs(spec.groups) do
            if group == opts.group then
                found = true
                break
            end
        end
        if not found then
            return nil, 'unknown append group: ' .. tostring(opts.group)
        end
    end
    local position = opts.pos
    if append and position ~= nil and position ~= 'first' and position ~= 'last' then
        if type(position) ~= 'table' then
            return nil, 'expected first, last, before or after'
        end
        local anchor = position.before or position.after
        local count = 0
        for key in pairs(position) do
            count = count + 1
            if key ~= 'before' and key ~= 'after' then
                return nil, 'expected first, last, before or after'
            end
        end
        if count ~= 1 or type(anchor) ~= 'string' or anchor == '' or anchor:find('%c') then
            return nil, 'expected first, last, before or after'
        end
    end
    if opts.extra ~= nil and type(opts.extra) ~= 'table' then
        return nil, 'expected a table of slot-specific options'
    end
    if spec.normalize_options then
        local ok, extra = pcall(spec.normalize_options, copy_value(opts.extra or {}))
        if not ok or type(extra) ~= 'table' then
            return nil, 'invalid slot-specific options'
        end
        opts.extra = copy_value(extra)
    end
    return opts
end

---@private
---@param session DefineSession
---@param sites   table<string, TargetSite>
---@param entry   Contribution
---@return Contribution?
function CompositionAssembler:_select(session, sites, entry)
    for _, target in ipairs(entry.targets or {}) do
        local site = sites[target.slot]
        local reason = excluded(session, target, site)
        if reason then
            self:_warn(target.slot, reason, entry, site and site.path)
        elseif site and site.spec.require_name and not entry.opts.name then
            self:_warn(target.slot, 'named contribution required', entry, site.path)
            return nil
        elseif not site or not site.spec:allows('append') then
            self:_warn(target.slot, 'target does not allow append', entry)
            return nil
        else
            local options, option_reason = self:_prepare_options(site.spec, entry)
            if not options then
                self:_warn(target.slot, option_reason or 'invalid binding options', entry, site.path)
                return nil
            end
            local ok, widget = pcall(builder_mod.call_factory, target, session, entry.scope_id)
            if not ok then
                self:_warn(target.slot, 'factory failed: ' .. tostring(widget), entry)
                return nil
            end
            local selected = Contribution(
                target.slot, widget, 'append', options, entry.scope_id, entry.sequence, entry.scope_sequence
            )
            self._prevalidated[selected] = { spec = site.spec, opts = options }
            if site.wrap then
                self._destinations[selected] = site.wrap
            end
            return selected
        end
    end
end

--- Replace each deferred record in place in the ordering, never in the source snapshot.
---@param sites table<string, TargetSite>
function CompositionAssembler:select_targets(sites)
    local session = self._session
    if self._selected or not session or session.phase ~= 'sealed' then
        raise(std.RuntimeError('target selection requires a fresh assembler and a sealed session'))
        return
    end
    self._selected = true
    local resolved = {}
    for _, entry in ipairs(self.contributions) do
        if entry.targets then
            local selected = self:_select(session, sites, entry)
            if selected then
                resolved[#resolved + 1] = selected
            end
        else
            resolved[#resolved + 1] = entry
        end
    end
    self.contributions = resolved
end

---@param spec         SlotSpec
---@param contribution Contribution
---@return _CompositionAssemblerContribution?
function CompositionAssembler:_normalize(spec, contribution)
    local widget = contribution.widget
    if not widget then
        self:_warn(spec.id, 'deferred contribution requires target selection', contribution)
        return nil
    end
    local operation = contribution.op or spec.default_op
    if operation == nil then
        self:_warn(spec.id, 'contribution has no operation and SlotSpec has no default', contribution)
        return nil
    end
    if not spec:allows(operation) then
        self:_warn(spec.id, string.format("operation '%s' is not allowed", operation), contribution)
        return nil
    end
    local prepared = self._prevalidated[contribution]
    local opts
    if prepared and prepared.spec == spec then
        opts = copy_table(prepared.opts)
    else
        local reason
        opts, reason = self:_prepare_options(spec, contribution)
        if not opts then
            self:_warn(spec.id, reason or 'invalid binding options', contribution)
            return nil
        end
    end
    local name = contribution.opts.name
    if spec.validate ~= nil then
        local ok, result = pcall(spec.validate, widget, copy_table(opts), contribution:copy())
        if not ok or result == false or type(result) == 'string' then
            self:_warn(spec.id, type(result) == 'string' and result or 'contribution failed validation', contribution)
            return nil
        end
    end
    local result = {
        contribution = contribution,
        widget = widget,
        operation = operation,
        opts = opts,
        local_name = name
    }
    return result --[[@as _CompositionAssemblerContribution]]
end

---@class define._SlotPlan
---@field winner?  _CompositionAssemblerContribution
---@field appends  _CompositionAssemblerContribution[]
---@field matching Contribution[]

--- Cache validation and arbitration. Discovery cannot call a Slot builder.
---@private
---@param wrap SlotWrap
---@return _SlotPlan
function CompositionAssembler:_plan(wrap)
    local cached = self._plans[wrap]
    if cached then
        return cached
    end
    local spec = wrap.spec
    ---@type _SlotPlan
    local plan = { appends = {}, matching = {} }
    local sets = {}
    for _, source in ipairs(self.contributions) do
        if not source.targets and source.slot_id == spec.id and not self._destinations[source] then
            plan.matching[#plan.matching + 1] = source
            local entry = self:_normalize(spec, source)
            if entry then
                if entry.operation == 'append' then
                    plan.appends[#plan.appends + 1] = entry
                elseif entry.operation == 'set' then
                    sets[#sets + 1] = entry
                else
                    plan.winner = entry
                end
            end
        end
    end
    for _, entry in ipairs(sets) do
        if not plan.winner then
            plan.winner = entry
        elseif plan.winner.operation == 'replace' then
            self:_warn(spec.id, 'set contribution ignored because replace won', entry.contribution)
        else
            self:_warn(spec.id, 'later set contribution ignored; the first valid set wins', entry.contribution)
        end
    end
    self._plans[wrap] = plan
    return plan
end

---@class define._Discovery
---@field sites   table<string, TargetSite>
---@field pending table<string, integer>

local function silent() end

---@private
---@param widget    Widget
---@param scan      _Discovery
---@param path      string
---@param owner?    string
---@param unstable? string
function CompositionAssembler:_discover(widget, scan, path, owner, unstable)
    if not std.isinstance(widget, Widget) then
        self:_warn('<tree>', 'non-Widget child at ' .. path, nil, path, owner)
        return
    end
    if self._active[widget] then
        self:_warn('<tree>', 'containment cycle', nil, path, owner)
        if std.isinstance(widget, SlotWrap) then
            local site = scan.sites[widget.spec.id]
            if site then
                site.excluded = 'containment cycle: ' .. path
            end
        end
        return
    end
    self._active[widget] = true
    if std.isinstance(widget, SlotWrap) then
        ---@cast widget SlotWrap
        local spec = widget.spec
        local id = spec.id
        path = path .. '/' .. id
        local site = scan.sites[id]
        local declared_owner = modules_mod.split_name(id)
        if owner ~= declared_owner or (not owner and id:match('^ext%.')) then
            self:_warn(id, 'target owner mismatch', nil, path, owner)
        elseif site then
            site.excluded = 'duplicate mount: ' .. tostring(site.path) .. ' and ' .. path
            self:_warn(id, site.excluded, nil, path, owner)
        else
            scan.sites[id] = { spec = spec, wrap = widget, owner = owner, path = path, excluded = unstable }
        end
        local plan = self:_plan(widget)
        if not spec.forwards_children then
            unstable = unstable or 'dynamic ancestor: ' .. id
        end
        if plan.winner then
            self:_discover(plan.winner.widget, scan, path, plan.winner.contribution.scope_id, unstable)
        elseif spec.default_op == 'append' or #plan.appends > 0 then
            local items = order.sort(spec, widget.default_value, plan.appends, silent)
            local pending = scan.pending[id] or 0
            if pending > 0 and spec.append_limit
                and #widget:child_widgets() + #plan.appends + pending > spec.append_limit then
                unstable = unstable or 'unstable ancestor limit: ' .. id
            end
            local included = {}
            for index, item in ipairs(items) do
                included[item.widget] = true
                self:_discover(item.widget, scan, path .. '/' .. index, item.scope_id or owner, unstable)
            end
            if pending > 0 then
                for _, entry in ipairs(plan.appends) do
                    if type(entry.opts.pos) == 'table' and not included[entry.widget] then
                        self:_discover(
                            entry.widget, scan, path, entry.contribution.scope_id,
                            unstable or 'unresolved ancestor position: ' .. id
                        )
                    end
                end
            end
        else
            for index, child in ipairs(widget:child_widgets()) do
                self:_discover(child, scan, path .. '/' .. index, owner, unstable)
            end
        end
    else
        for index, child in ipairs(widget:child_widgets()) do
            self:_discover(child, scan, path .. '/' .. index, owner, unstable)
        end
    end
    self._active[widget] = nil
end

---@private
---@param wrap    SlotWrap
---@param origins table<Widget, string>
---@return Widget?
function CompositionAssembler:_resolve(wrap, origins)
    local plan, spec = self:_plan(wrap), wrap.spec
    for _, source in ipairs(plan.matching) do
        self._used[source] = true
    end
    local winner = plan.winner
    if winner then
        for _, entry in ipairs(plan.appends) do
            self:_warn(
                spec.id, 'append contribution ignored because ' .. winner.operation .. ' won', entry.contribution
            )
        end
        origins[winner.widget] = winner.contribution.scope_id
        return spec:build(winner.widget, copy_table(winner.opts))
    end
    local entries = {}
    for _, entry in ipairs(plan.appends) do
        entries[#entries + 1] = entry
    end
    for _, source in ipairs(self.contributions) do
        if self._destinations[source] == wrap then
            self._used[source] = true
            local entry = self:_normalize(spec, source)
            if entry then
                entries[#entries + 1] = entry
            end
        end
    end
    local opts = copy_table(spec.default_opts)
    if #entries == 0 and spec.default_op ~= 'append' then
        return spec:build(copy_value(wrap.default_value), opts)
    end
    local items = order.sort(spec, wrap.default_value, entries, function (message, source)
        self:_warn(spec.id, message, source)
    end)
    local children = {}
    for index, item in ipairs(items) do
        children[index] = item.widget
        if item.scope_id then
            origins[item.widget] = item.scope_id
        end
    end
    if spec.entry_builder then
        return framework_builder_mod.validate_result(spec.entry_builder(order.view(items, copy_value), opts), spec.id)
    end
    return spec:build(children, opts)
end

---@private
---@param widget  Widget
---@param path    string
---@param origins table<Widget, string>
---@param owner?  string
---@return Widget?
function CompositionAssembler:_assemble_widget(widget, path, origins, owner)
    if not std.isinstance(widget, Widget) then
        if owner then
            self:_warn('<tree>', 'non-Widget child at ' .. path, nil, path, owner)
            return nil
        end
        raise(std.TypeError('non-Widget child at ' .. path))
    end
    owner = origins[widget] or owner
    if self._active[widget] then
        self:_warn('<tree>', 'containment cycle', nil, path, owner)
        return nil
    end
    self._active[widget] = true
    if std.isinstance(widget, SlotWrap) then
        ---@cast widget SlotWrap
        local spec = widget.spec
        path = path .. '/' .. spec.id
        local sources = setmetatable({}, { __index = origins })
        local ok, built = pcall(self._resolve, self, widget, sources)
        if not ok then
            local message = 'builder failed at ' .. path .. ': ' .. tostring(built)
            if not owner then
                raise(std.RuntimeError(message))
            end
            self:_warn(spec.id, message, nil, path, owner)
            built = nil
        end
        local child = built or spec.empty_widget
        local resolved = child and self:_assemble_widget(child, path, sources, owner)
        self._active[widget] = nil
        return resolved
    end
    local replacements = {}
    for index, child in ipairs(widget:child_widgets()) do
        replacements[child] = self:_assemble_widget(child, path .. '/' .. index, origins, owner) or removed
    end
    local clone = widget_copy(widget)
    if next(replacements) then
        local target = widget_data(clone)
        for key, value in pairs(target) do
            if key ~= '__class' then
                target[key] = copy_child_value(value, replacements)
            end
        end
    end
    self._active[widget] = nil
    return clone
end

---@param widget Widget
local function check_resolved(widget)
    if std.isinstance(widget, SlotWrap) then
        raise(std.RuntimeError('unresolved SlotWrap: ' .. widget.spec.id))
    end
    for _, child in ipairs(widget:child_widgets()) do
        check_resolved(child)
    end
end

---@param root Widget
---@return Widget root
---@return _CompositionAssemblerDiagnostic[] diagnostics
function CompositionAssembler:assemble(root)
    if not std.isinstance(root, Widget) then
        raise(std.TypeError('CompositionAssembler.root must be a Widget'))
    end
    self._used, self._plans, self._active = {}, {}, {}
    if not self._selected then
        self._prevalidated = {}
    end
    if not self._selected then
        self.diagnostics = {}
        if self._session then
            ---@type _Discovery
            local scan = { sites = {}, pending = {} }
            for _, entry in ipairs(self.contributions) do
                for _, target in ipairs(entry.targets or {}) do
                    scan.pending[target.slot] = (scan.pending[target.slot] or 0) + 1
                end
            end
            self:_discover(root, scan, 'root')
            self:select_targets(scan.sites)
        end
    end
    local result = assert(self:_assemble_widget(root, 'root', {}), 'application root resolved to nil')
    check_resolved(result)
    for _, contribution in ipairs(self.contributions) do
        if not self._used[contribution] then
            self:_warn(contribution.slot_id, 'no matching SlotSpec in the assembled tree', contribution)
        end
    end
    return result, self.diagnostics
end

M.SlotSpec = SlotSpec
M.SlotWrap = SlotWrap
M.Contribution = Contribution
M.ContributionRegistry = ContributionRegistry
M.CompositionAssembler = CompositionAssembler

return M
