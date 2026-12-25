-- Initialization-only builders reuse the framework result boundary.
---@namespace elxosc
---@using elxosc
---@using elxosc.define

local std = require 'elxlibs.std'
local builder_mod = require 'src.widgets.builder'

local type = type

---@class mod.define.src.builder
local M = {}

---@alias define.SlotBuilder fun(value: Widget | Widget[] | nil, opts: SpecOptions?): Widget?

---@class define.BindingContext
---@field slot       string
---@field try_import fun(self: BindingContext, name: string): table?, string?

---@alias define.BindingFactory fun(context: BindingContext): Widget

--- Expire the capability even if the callback failed or copied the function.
---@param target  BindingTarget
---@param session DefineSession
---@param scope   string
---@return Widget
function M.call_factory(target, session, scope)
    local active = true
    ---@type BindingContext
    local context = {
        slot = target.slot,
        try_import = function (_, name)
            if not active then
                std.raise(std.RuntimeError('binding context expired for ' .. scope))
            end
            return session:try_import(scope, name)
        end
    }
    local ok, value = pcall(target.build, context)
    active = false
    if not ok then
        std.raise(value)
    end
    local widget = builder_mod.validate_result(value, 'binding factory')
    return (assert(widget, 'binding factory must return a Widget'))
end

---@param callback SlotBuilder
---@param value    Widget | Widget[] | nil
---@param opts     SpecOptions?
---@param name     string
---@return Widget?
function M.call_slot(callback, value, opts, name)
    name = type(name) == 'string' and name ~= '' and name or 'SlotBuilder'
    builder_mod.validate_callback(callback, name)
    return builder_mod.validate_result(callback(value, opts), name)
end

return M
