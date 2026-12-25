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
local setmetatable = debug.setmetatable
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
---@field op       SlotOperation?
---@field pos      SlotPosition?
---@field priority number?
---@field name     string?
---@field key      any?
---@field [string] any

---@class define.SlotSpecOptions
---@field id            string
---@field allow         SlotOperation[] | table<SlotOperation, boolean>?
---@field default_op    SlotOperation?
---@field default_opts  SpecOptions?
---@field default_value Widget | Widget[]?
---@field builder?      SlotBuilder
---@field append_limit  integer?
---@field identity?     fun(opts: SpecOptions, contribution: Contribution): string?
---@field validate?     fun(value: Widget, opts: SpecOptions, contribution: Contribution): boolean | string

---@class define.SlotSpec: std.object
---@field id            string
---@field allow         table<SlotOperation, true>
---@field default_op    SlotOperation?
---@field default_opts  SpecOptions
---@field default_value Widget | Widget[]?
---@field builder       SlotBuilder
---@field append_limit  integer?
---@field identity      fun(opts: SpecOptions, contribution: Contribution): string?
---@field validate?     fun(value: Widget, opts: SpecOptions, contribution: Contribution): boolean | string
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
    self.identity = options.identity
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
    local operation = opts and opts.op or nil
    if operation ~= nil and operation ~= 'replace' and operation ~= 'set' and operation ~= 'append' then
        raise(std.ValueError(string.format("unknown Slot operation '%s'", tostring(operation))))
    end
    local owner = scope_id or '<anonymous>'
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
---@field level    string
---@field slot_id  string
---@field message  string
---@field scope_id string?
---@field sequence int?
---@field name?    string

---@class define.TargetSite
---@field spec      SlotSpec
---@field owner?    string
---@field excluded? string

---@class define.AssemblyOptions
---@field session?    DefineSession
---@field on_warning? fun(diagnostic: _CompositionAssemblerDiagnostic)

---@class define._CompositionAssemblerContribution
---@field widget       Widget
---@field opts         SpecOptions
---@field operation    SlotOperation
---@field contribution Contribution
---@field identity     string?

---@class define.CompositionAssembler: std.object
---@field contributions     Contribution[]
---@field diagnostics       _CompositionAssemblerDiagnostic[]
---@field on_warning        fun(diagnostic: _CompositionAssemblerDiagnostic)?
---@field _used             table<Contribution, true>
---@field private _session  DefineSession?
---@field private _selected boolean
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
    setmetatable(clone, getmetatable(widget))
    return clone --[[@as Widget]]
end

local function widget_array(value)
    return type(value) == 'table' and not std.isinstance(value, Widget)
end

local function copy_child_value(value, replacements)
    if replacements[value] ~= nil then
        return replacements[value]
    end
    if not widget_array(value) then
        return value
    end
    local changed = false
    local copy = {}
    for key, item in pairs(value) do
        local replacement = replacements[item]
        if replacement ~= nil then
            copy[key] = replacement
            changed = true
        else
            copy[key] = item
        end
    end
    return changed and copy or value
end

local function merge_options(defaults, supplied)
    local result = copy_table(defaults)
    for key, value in pairs(supplied or {}) do
        result[key] = value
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
    self._used = {}
end

---@param slot_id      string
---@param message      string
---@param contribution Contribution?
function CompositionAssembler:_warn(slot_id, message, contribution)
    local diagnostic = {
        level = 'warning',
        slot_id = slot_id,
        message = message,
        scope_id = contribution and contribution.scope_id or nil,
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
            self:_warn(target.slot, reason, entry)
        elseif not site or not site.spec:allows('append') then
            self:_warn(target.slot, 'target does not allow append', entry)
            return nil
        else
            local ok, widget = pcall(builder_mod.call_factory, target, session, entry.scope_id)
            if not ok then
                self:_warn(target.slot, 'factory failed: ' .. tostring(widget), entry)
                return nil
            end
            return Contribution(
                target.slot, widget, 'append', entry.opts, entry.scope_id, entry.sequence, entry.scope_sequence
            )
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

---@param spec SlotSpec
function CompositionAssembler:_matching(spec)
    local result = {}
    for _, contribution in ipairs(self.contributions) do
        if contribution.slot_id == spec.id then
            result[#result + 1] = contribution
            self._used[contribution] = true
        end
    end
    return result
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
    if operation == 'append' and contribution.opts.key ~= nil then
        self:_warn(spec.id, 'callers cannot set append identity/key', contribution)
        return nil
    end
    local opts = merge_options(spec.default_opts, contribution.opts)
    opts.op = nil
    if opts.priority ~= nil and type(opts.priority) ~= 'number' then
        self:_warn(spec.id, 'append priority must be numeric', contribution)
        return nil
    end
    if spec.validate ~= nil then
        local ok, result = pcall(spec.validate, widget, opts, contribution)
        if not ok or result == false then
            self:_warn(spec.id, type(result) == 'string' and result or 'contribution failed validation', contribution)
            return nil
        end
    end
    return { contribution = contribution, widget = widget, operation = operation, opts = opts }
end

---@param items _CompositionAssemblerContribution[]
local function sort_by_priority(items)
    table.sort(items, function (left, right)
        local left_priority = left.opts.priority or 0
        local right_priority = right.opts.priority or 0
        if left_priority ~= right_priority then
            return left_priority > right_priority
        end
        return left.contribution.sequence < right.contribution.sequence
    end)
end

---@param spec    SlotSpec
---@param entries _CompositionAssemblerContribution[]
function CompositionAssembler:_append_value(spec, entries)
    local items = {}
    local identities = {}
    local defaults = spec.default_value
    if defaults ~= nil and not widget_array(defaults) then
        self:_warn(spec.id, 'append SlotSpec.default_value must be a Widget array')
    elseif defaults ~= nil then
        for index, widget in ipairs(defaults) do
            if std.isinstance(widget, Widget) then
                local identity = 'default:' .. tostring(index)
                items[#items + 1] = { widget = widget, identity = identity, opts = {} }
                identities[identity] = true
            else
                self:_warn(spec.id, 'append SlotSpec.default_value contains a non-Widget')
            end
        end
    end

    ---@type _CompositionAssemblerContribution[]
    local pending = {}
    for _, entry in ipairs(entries) do
        local item = { widget = entry.widget, opts = entry.opts, contribution = entry.contribution }
        local identity
        if spec.identity ~= nil then
            local ok, result = pcall(spec.identity, entry.opts, entry.contribution)
            if ok then
                identity = result
            end
        end
        identity = identity or entry.opts.name
            or (entry.contribution.scope_id .. ':' .. tostring(entry.contribution.scope_sequence))
        if type(identity) ~= 'string' or identity == '' then
            self:_warn(spec.id, 'append contribution has no usable identity', entry.contribution)
        elseif identities[identity] then
            self:_warn(spec.id, string.format("duplicate append identity '%s'", identity), entry.contribution)
        else
            item.identity = identity
            identities[identity] = true
            pending[#pending + 1] = item
        end
    end
    sort_by_priority(pending)

    local known = {}
    for identity in pairs(identities) do
        known[identity] = true
    end
    local by_identity = {}
    for index, item in ipairs(items) do
        by_identity[item.identity] = index
    end

    local function insert_item(item, index)
        table.insert(items, index, item)
        for position = index, #items do
            by_identity[items[position].identity] = position
        end
    end

    local unresolved = pending
    while #unresolved > 0 do
        local next_round = {}
        local progressed = false
        for _, item in ipairs(unresolved) do
            local position = item.opts.pos
            if position == nil then
                position = 'last'
            end
            if position == 'first' then
                insert_item(item, 1)
                progressed = true
            elseif position == 'last' then
                insert_item(item, #items + 1)
                progressed = true
            elseif type(position) == 'table' and (position.before ~= nil or position.after ~= nil) then
                local target = position.before or position.after
                if not known[target] then
                    self:_warn(
                        spec.id, string.format("append position target '%s' is unresolved", tostring(target)),
                        item.contribution
                    )
                    progressed = true
                elseif by_identity[target] == nil then
                    next_round[#next_round + 1] = item
                elseif position.before ~= nil then
                    insert_item(item, by_identity[target])
                    progressed = true
                else
                    insert_item(item, by_identity[target] + 1)
                    progressed = true
                end
            else
                self:_warn(spec.id, 'append pos must be first, last, before or after', item.contribution)
                progressed = true
            end
        end
        if #next_round > 0 and not progressed then
            for _, item in ipairs(next_round) do
                self:_warn(spec.id, 'append relative positions form a cycle', item.contribution)
            end
            break
        end
        unresolved = next_round
    end

    if spec.append_limit ~= nil and #items > spec.append_limit then
        for index = spec.append_limit + 1, #items do
            self:_warn(spec.id, 'append contribution exceeds SlotSpec.append_limit', items[index].contribution)
        end
        while #items > spec.append_limit do
            table.remove(items)
        end
    end

    local value = {}
    for _, item in ipairs(items) do
        value[#value + 1] = item.widget
    end
    return value
end

---@param spec          SlotSpec
---@param default_value Widget | Widget[]?
function CompositionAssembler:_resolve(spec, default_value)
    local matching = self:_matching(spec)
    local entries = {}
    for _, contribution in ipairs(matching) do
        local entry = self:_normalize(spec, contribution)
        if entry ~= nil then
            entries[#entries + 1] = entry
        end
    end

    ---@type _CompositionAssemblerContribution[]
    local replacements = {}
    ---@type _CompositionAssemblerContribution[]
    local sets = {}
    ---@type _CompositionAssemblerContribution[]
    local appends = {}
    for _, entry in ipairs(entries) do
        if entry.operation == 'replace' then
            replacements[#replacements + 1] = entry
        elseif entry.operation == 'set' then
            sets[#sets + 1] = entry
        else
            appends[#appends + 1] = entry
        end
    end

    local value = default_value
    local selected_opts = spec.default_opts
    if #replacements > 0 then
        local selected = replacements[#replacements]
        if selected == nil then
            return spec:build(value, selected_opts)
        end
        value = selected.widget
        selected_opts = selected.opts
        for _, entry in ipairs(sets) do
            self:_warn(spec.id, 'set contribution ignored because replace won', entry.contribution)
        end
        for _, entry in ipairs(appends) do
            self:_warn(spec.id, 'append contribution ignored because replace won', entry.contribution)
        end
    elseif #sets > 0 then
        value = sets[1].widget
        selected_opts = sets[1].opts
        for index = 2, #sets do
            self:_warn(spec.id, 'later set contribution ignored; the first valid set wins', sets[index].contribution)
        end
        for _, entry in ipairs(appends) do
            self:_warn(spec.id, 'append contribution ignored because set won', entry.contribution)
        end
    elseif #appends > 0 or spec.default_op == 'append' then
        value = self:_append_value(spec, appends)
        selected_opts = spec.default_opts
    end
    return spec:build(value, selected_opts)
end

---@param widget Widget?
function CompositionAssembler:_assemble_widget(widget)
    if widget == nil then
        return nil
    end
    if std.isinstance(widget, SlotWrap) then
        return self:_assemble_widget(self:_resolve(widget.spec, widget.default_value))
    end
    if not std.isinstance(widget, Widget) then
        raise(std.TypeError('CompositionAssembler encountered a non-Widget child'))
    end

    local children = widget:child_widgets()
    if #children == 0 then
        return widget_copy(widget)
    end
    local replacements = {}
    for _, child in ipairs(children) do
        replacements[child] = self:_assemble_widget(child)
    end
    local clone = widget_copy(widget)
    local target = widget_data(clone)
    for key, value in pairs(target) do
        if key ~= '__class' then
            target[key] = copy_child_value(value, replacements)
        end
    end
    return clone
end

---@param root Widget
---@return Widget root
---@return _CompositionAssemblerDiagnostic[] diagnostics
function CompositionAssembler:assemble(root)
    if not std.isinstance(root, Widget) then
        raise(std.TypeError('CompositionAssembler.root must be a Widget'))
    end
    if not self._selected then
        self.diagnostics = {}
    end
    self._used = {}
    local result = self:_assemble_widget(root)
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
