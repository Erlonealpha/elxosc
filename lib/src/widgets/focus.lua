-- Minimal single-focus management for text editing controls. Only one
-- FocusNode holds primary focus per FocusManager; pointer downs outside the
-- focused node's render subtree automatically unfocus it.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local framework_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local sized_box_mod = require 'src.widgets.sized_box'

local ipairs = ipairs
local pairs = pairs
local type = type

local raise = std.raise
local InheritedWidget = framework_mod.InheritedWidget
local StatefulWidget = framework_mod.StatefulWidget
local State = state_mod.State
local SizedBox = sized_box_mod.SizedBox

---@class mod.src.widgets.focus
local M = {}

---@param path   { node: RenderObject, point: Offset } []
---@param target RenderObject
---@return boolean
local function path_contains_target(path, target)
    for _, entry in ipairs(path) do
        local node = entry.node
        while node ~= nil do
            if node == target then
                return true
            end
            node = node.parent
        end
    end
    return false
end

-- == FocusNode ==============================================================

---@alias FocusListener fun(focused: boolean)

---@class _FocusNodeOptions
---@field wants_text_input? boolean

---@class FocusNode: std.object
---@field wants_text_input   boolean
---@field private _focused   boolean
---@field _manager           FocusManager?
---@field _render_node       RenderObject?
---@field private _listeners table<FocusListener, true>
---@field private _disposed  boolean
---@overload fun(options?: _FocusNodeOptions): self
local FocusNode = std.class.new('FocusNode')

---@param options _FocusNodeOptions?
function FocusNode:__init(options)
    if options ~= nil and type(options) ~= 'table' then
        raise(std.TypeError('FocusNode expects an options table or nil'))
    end
    self.wants_text_input = options ~= nil and options.wants_text_input == true
    self._focused = false
    self._manager = nil
    self._render_node = nil
    self._listeners = {}
    self._disposed = false
end

---@return boolean
function FocusNode:has_focus()
    return self._focused and not self._disposed
end

---@param callback FocusListener
---@return fun(): boolean
function FocusNode:add_listener(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('FocusNode listener must be a function'))
    end
    self._listeners[callback] = true
    local active = true
    return function ()
        if not active then
            return false
        end
        active = false
        self._listeners[callback] = nil
        return true
    end
end

---@param manager     FocusManager?
---@param render_node RenderObject?
function FocusNode:_attach(manager, render_node)
    if self._disposed then
        return
    end
    if self._manager ~= nil and self._manager ~= manager and self._focused then
        self._manager:unfocus(self)
    end
    self._manager = manager
    self._render_node = render_node
end

---@param render_node RenderObject?
function FocusNode:_set_render_node(render_node)
    self._render_node = render_node
end

---@param focused boolean
function FocusNode:_set_focused(focused)
    if self._focused == focused then
        return
    end
    self._focused = focused
    local snapshot = {}
    for listener in pairs(self._listeners) do
        snapshot[#snapshot + 1] = listener
    end
    for _, listener in ipairs(snapshot) do
        listener(focused)
    end
end

---@return boolean
function FocusNode:request_focus()
    if self._disposed then
        return false
    end
    if self._manager ~= nil then
        return self._manager:request_focus(self)
    end
    if self._focused then
        return false
    end
    self:_set_focused(true)
    return true
end

---@return boolean
function FocusNode:unfocus()
    if self._manager ~= nil then
        return self._manager:unfocus(self)
    end
    if not self._focused then
        return false
    end
    self:_set_focused(false)
    return true
end

function FocusNode:dispose()
    if self._disposed then
        return
    end
    self:unfocus()
    self._disposed = true
    self._manager = nil
    self._render_node = nil
    self._listeners = {}
end

-- == FocusManager ===========================================================

---@alias FocusManagerListener fun(primary: FocusNode?)

---@class FocusManager: std.object
---@field private _primary   FocusNode?
---@field private _listeners table<FocusManagerListener, true>
---@overload fun(): self
local FocusManager = std.class.new('FocusManager')

function FocusManager:__init()
    self._primary = nil
    self._listeners = {}
end

---@return FocusNode?
function FocusManager:primary_focus()
    return self._primary
end

---@return boolean
function FocusManager:has_focus()
    return self._primary ~= nil
end

---@return boolean
function FocusManager:wants_text_input()
    return self._primary ~= nil and self._primary.wants_text_input == true
end

---@param callback FocusManagerListener
---@return fun(): boolean
function FocusManager:add_listener(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('FocusManager listener must be a function'))
    end
    self._listeners[callback] = true
    local active = true
    return function ()
        if not active then
            return false
        end
        active = false
        self._listeners[callback] = nil
        return true
    end
end

function FocusManager:_notify()
    local snapshot = {}
    for listener in pairs(self._listeners) do
        snapshot[#snapshot + 1] = listener
    end
    local primary = self._primary
    for _, listener in ipairs(snapshot) do
        listener(primary)
    end
end

---@param node FocusNode
---@return boolean
function FocusManager:request_focus(node)
    if not std.isinstance(node, FocusNode) then
        raise(std.TypeError('FocusManager:request_focus expects a FocusNode'))
    end
    if self._primary == node then
        return false
    end
    ---@type FocusNode?
    local previous = self._primary
    self._primary = node
    node._manager = self
    if previous ~= nil then
        previous:_set_focused(false)
    end
    node:_set_focused(true)
    self:_notify()
    return true
end

---@param node FocusNode?
---@return boolean
function FocusManager:unfocus(node)
    if self._primary == nil then
        return false
    end
    if node ~= nil and self._primary ~= node then
        return false
    end
    local previous = self._primary
    self._primary = nil
    previous:_set_focused(false)
    self:_notify()
    return true
end

---@param path { node: RenderObject, point: Offset } []
function FocusManager:handle_pointer_down(path)
    local primary = self._primary
    if primary == nil then
        return
    end
    local target = primary._render_node
    if target == nil or not path_contains_target(path, target) then
        self:unfocus(primary)
    end
end

-- == FocusScope & FocusRoot =================================================

---@class _FocusScopeOptions
---@field manager FocusManager
---@field child   Widget?
---@field key     any?

---@class FocusScope: InheritedWidget
---@field manager FocusManager
---@overload fun(options: _FocusScopeOptions): self
local FocusScope = std.class.new('FocusScope', InheritedWidget)
local FocusScopeClass = FocusScope --[[@as std.class]]

---@param options _FocusScopeOptions
function FocusScope:__init(options)
    if type(options) ~= 'table' or not std.isinstance(options.manager, FocusManager) then
        raise(std.TypeError('FocusScope.manager must be a FocusManager'))
    end
    self.key = options.key
    self.manager = options.manager
    self.child = options.child
end

---@param old_widget FocusScope
---@return boolean
function FocusScope:update_should_notify(old_widget)
    return self.manager ~= old_widget.manager
end

---@param context BuildContext?
---@return FocusManager?
function FocusScope.maybe_of(context)
    if context == nil or type(context.get_inherited_widget_of_exact_type) ~= 'function' then
        return nil
    end
    local scope = context:get_inherited_widget_of_exact_type(FocusScopeClass) --[[@as FocusScope?]]
    return scope and scope.manager or nil
end

---@class _FocusRootOptions
---@field manager? FocusManager
---@field child?   Widget
---@field key?     any

---@class FocusRoot: StatefulWidget
---@field manager FocusManager?
---@field child   Widget?
---@overload fun(options?: _FocusRootOptions): self
local FocusRoot = std.class.new('FocusRoot', StatefulWidget)

---@param options _FocusRootOptions?
function FocusRoot:__init(options)
    options = options or {}
    self.key = options.key
    self.manager = options.manager
    if self.manager ~= nil and not std.isinstance(self.manager, FocusManager) then
        raise(std.TypeError('FocusRoot.manager must be a FocusManager or nil'))
    end
    self.child = options.child
end

---@return Widget[]
function FocusRoot:child_widgets()
    return self.child and { self.child } or {}
end

---@class FocusRootState: State
---@field widget                FocusRoot
---@field manager               FocusManager
---@field private _render_owner RenderOwner?
---@field private _unsub_down   (fun(): boolean)?
---@overload fun(): self
local FocusRootState = std.class.new('FocusRootState', State)

function FocusRootState:__init()
    std.super(FocusRootState, self, State).__init(self)
    self.manager = nil
    self._render_owner = nil
    self._unsub_down = nil
end

function FocusRootState:init_state()
    local widget = self.widget --[[@as FocusRoot]]
    self.manager = widget.manager or FocusManager()
end

---@param old_widget FocusRoot
function FocusRootState:did_update_widget(old_widget)
    local widget = self.widget --[[@as FocusRoot]]
    if widget.manager ~= old_widget.manager then
        self.manager = widget.manager or FocusManager()
    end
end

---@param render_owner RenderOwner?
function FocusRootState:_bind_render_owner(render_owner)
    if self._render_owner == render_owner then
        return
    end
    if self._unsub_down ~= nil then
        self._unsub_down()
        self._unsub_down = nil
    end
    self._render_owner = render_owner
    if render_owner ~= nil and type(render_owner.add_pointer_down_listener) == 'function' then
        self._unsub_down = render_owner:add_pointer_down_listener(function (path)
            if self.manager ~= nil then
                self.manager:handle_pointer_down(path)
            end
        end)
    end
end

function FocusRootState:dispose()
    self:_bind_render_owner(nil)
    if self.manager ~= nil then
        self.manager:unfocus()
    end
end

---@param context BuildContext
---@return Widget
function FocusRootState:build(context)
    local render_owner = context and context.owner and context.owner.render_owner
    self:_bind_render_owner(render_owner)
    local widget = self.widget --[[@as FocusRoot]]
    return FocusScope({
        manager = self.manager,
        child = widget.child or SizedBox.shrink()
    })
end

---@return FocusRootState
function FocusRoot:create_state()
    return FocusRootState()
end

M.FocusNode = FocusNode
M.FocusManager = FocusManager
M.FocusScope = FocusScope
M.FocusRoot = FocusRoot
M.FocusRootState = FocusRootState

return M
