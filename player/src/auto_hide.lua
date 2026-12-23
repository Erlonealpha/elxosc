-- Player inactivity policy; framework visibility and animation stay reusable.
---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local opacity_mod = require 'src.render.opacity'
local visibility_mod = require 'src.widgets.visibility'

local State = state_mod.State
local RenderOpacity = opacity_mod.RenderOpacity
local Opacity = visibility_mod.Opacity
local error = error
local ipairs = ipairs
local math = math
local pairs = pairs
local type = type

local StatefulWidget = widget_mod.StatefulWidget
local InheritedWidget = widget_mod.InheritedWidget

---@class mod.player.src.auto_hide
local M = {}

-- == AutoHide ===============================================================

---@alias player.AutoHideEvent 'activity' | 'visibility' | 'leave' | 'keep_visible'

---@class player.AutoHideController: std.object
---@field visible                     boolean
---@field private _keep_visible_count integer
---@field private _listeners          table<fun(event: player.AutoHideEvent, visible: boolean, x: number?, y: number?, viewport: Rect?), true>
---@overload fun(visible: boolean?): self
local AutoHideController = std.class.new('AutoHideController')

---@param visible boolean?
function AutoHideController:__init(visible)
    if visible ~= nil and type(visible) ~= 'boolean' then
        error('AutoHideController.visible must be a boolean', 2)
    end
    self.visible = visible ~= false
    self._keep_visible_count = 0
    self._listeners = {}
end

---@param callback fun(event: player.AutoHideEvent, visible: boolean, x: number?, y: number?, viewport: Rect?)
---@return fun()
function AutoHideController:add_listener(callback)
    if type(callback) ~= 'function' then
        error('AutoHideController listener must be a function', 2)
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

---@param visible boolean
---@return boolean
function AutoHideController:set_visible(visible)
    if type(visible) ~= 'boolean' then
        error('AutoHideController:set_visible expects a boolean', 2)
    end
    if self.visible == visible then
        return false
    end
    self.visible = visible
    local listeners = {}
    for callback in pairs(self._listeners) do
        listeners[#listeners + 1] = callback
    end
    for _, callback in ipairs(listeners) do
        callback('visibility', visible)
    end
    return true
end

---@return boolean
function AutoHideController:show()
    return self:set_visible(true)
end

---@return boolean
function AutoHideController:hide()
    return self:set_visible(false)
end

---@param x        number?
---@param y        number?
---@param viewport Rect?
function AutoHideController:activity(x, y, viewport)
    local listeners = {}
    for callback in pairs(self._listeners) do
        listeners[#listeners + 1] = callback
    end
    for _, callback in ipairs(listeners) do
        callback('activity', self.visible, x, y, viewport)
    end
end

---@return boolean
function AutoHideController:is_keep_visible()
    return self._keep_visible_count > 0
end

---@return integer
function AutoHideController:keep_visible_count()
    return self._keep_visible_count
end

---@param _reason string?
---@return fun(): boolean
function AutoHideController:acquire_keep_visible(_reason)
    local previous = self._keep_visible_count
    self._keep_visible_count = previous + 1
    if previous == 0 then
        self:show()
        local listeners = {}
        for callback in pairs(self._listeners) do
            listeners[#listeners + 1] = callback
        end
        for _, callback in ipairs(listeners) do
            callback('keep_visible', true)
        end
    end
    local released = false
    return function ()
        if released then
            return false
        end
        released = true
        if self._keep_visible_count > 0 then
            self._keep_visible_count = self._keep_visible_count - 1
        end
        if self._keep_visible_count == 0 then
            local listeners = {}
            for callback in pairs(self._listeners) do
                listeners[#listeners + 1] = callback
            end
            for _, callback in ipairs(listeners) do
                callback('keep_visible', false)
            end
        end
        return true
    end
end

function AutoHideController:leave()
    local listeners = {}
    for callback in pairs(self._listeners) do
        listeners[#listeners + 1] = callback
    end
    for _, callback in ipairs(listeners) do
        callback('leave', self.visible)
    end
end

-- == AutoHideScope ==========================================================

---@class player._AutoHideScopeOptions
---@field controller AutoHideController
---@field child      Widget?
---@field key        any?

---@class player.AutoHideScope: InheritedWidget
---@field controller AutoHideController
---@overload fun(options: player._AutoHideScopeOptions): self
local AutoHideScope = std.class.new('AutoHideScope', InheritedWidget)

---@param options player._AutoHideScopeOptions
function AutoHideScope:__init(options)
    if type(options) ~= 'table' or not std.isinstance(options.controller, AutoHideController) then
        error('AutoHideScope.controller must be an AutoHideController', 2)
    end
    self.key = options.key
    self.controller = options.controller
    self.child = options.child
end

---@param old_widget player.AutoHideScope
---@return boolean
function AutoHideScope:update_should_notify(old_widget)
    return self.controller ~= old_widget.controller
end

---@param context BuildContext?
---@return AutoHideController?
function AutoHideScope.maybe_of(context)
    if context == nil or type(context.get_inherited_widget_of_exact_type) ~= 'function' then
        return nil
    end
    local scope = context:get_inherited_widget_of_exact_type(AutoHideScope) --[[@as player.AutoHideScope?]]
    return scope and scope.controller or nil
end

---@class player._AutoHideOptions
---@field child             Widget?
---@field controller        AutoHideController?
---@field timeout           number?             seconds of inactivity before hiding; zero disables timeout
---@field enabled           boolean?
---@field maintain_state    boolean?
---@field fade_duration     number?             seconds for frame-clock fade; zero disables fade
---@field bottom_hover      boolean?            reveal and retain only from the bottom hover zone
---@field hover_zone        number?             bottom hover zone height in logical pixels
---@field top_hover         boolean?            reveal and retain only from the top hover zone
---@field top_hover_enabled boolean?            application policy gate for the top zone
---@field top_hover_zone    number?             top hover zone height in logical pixels
---@field key               any?

---@class player.AutoHide: StatefulWidget
---@field child             Widget?
---@field controller        AutoHideController
---@field timeout           number
---@field enabled           boolean
---@field maintain_state    boolean
---@field fade_duration     number
---@field bottom_hover      boolean
---@field hover_zone        number
---@field top_hover         boolean
---@field top_hover_enabled boolean
---@field top_hover_zone    number
---@overload fun(options?: _AutoHideOptions): self
local AutoHide = std.class.new('AutoHide', StatefulWidget)

---@param options _AutoHideOptions?
function AutoHide:__init(options)
    options = options or {}
    self.key = options.key
    self.child = options.child
    self.controller = options.controller or AutoHideController()
    self.timeout = options.timeout == nil and 3 or options.timeout
    self.enabled = options.enabled ~= false
    self.maintain_state = options.maintain_state ~= false
    self.fade_duration = options.fade_duration == nil and 0.15 or options.fade_duration
    self.bottom_hover = options.bottom_hover == true
    self.hover_zone = options.hover_zone == nil and 175 or options.hover_zone
    self.top_hover = options.top_hover == true
    self.top_hover_enabled = options.top_hover_enabled == nil and true or options.top_hover_enabled
    self.top_hover_zone = options.top_hover_zone == nil and 40 or options.top_hover_zone
    if type(self.top_hover_enabled) ~= 'boolean' then
        error('AutoHide.top_hover_enabled must be a boolean', 2)
    end
    if type(self.timeout) ~= 'number' or self.timeout < 0 or self.timeout == math.huge or self.timeout ~= self.timeout then
        error('AutoHide.timeout must be a finite non-negative number', 2)
    end
    if type(self.fade_duration) ~= 'number' or self.fade_duration < 0
        or self.fade_duration == math.huge or self.fade_duration ~= self.fade_duration then
        error('AutoHide.fade_duration must be a finite non-negative number', 2)
    end
    if type(self.hover_zone) ~= 'number' or self.hover_zone < 0
        or self.hover_zone == math.huge or self.hover_zone ~= self.hover_zone then
        error('AutoHide.hover_zone must be a finite non-negative number', 2)
    end
    if type(self.top_hover_zone) ~= 'number' or self.top_hover_zone < 0
        or self.top_hover_zone == math.huge or self.top_hover_zone ~= self.top_hover_zone then
        error('AutoHide.top_hover_zone must be a finite non-negative number', 2)
    end
    if not std.isinstance(self.controller, AutoHideController) then
        error('AutoHide.controller must be an AutoHideController', 2)
    end
end

---@class player.AutoHideState: State
---@field widget                AutoHide
---@field private _policy_cache _TreeQueryCache?
---@field elapsed               number
---@field opacity               number
---@field hidden                boolean
---@field _remove_listener      fun()?
---@field _ticker               Ticker?
---@field _fade_controller      AnimationController?
---@field _fade_listener        fun(controller: AnimationController)?
---@overload fun(): self
local AutoHideState = std.class.new('AutoHideState', State)

function AutoHideState:__init()
    std.super(AutoHideState, self, State).__init(self)
    self.elapsed = 0
    self.opacity = 1
    self.hidden = false
    self._remove_listener = nil
    self._ticker = nil
    self._fade_controller = nil
    self._fade_listener = nil
end

---@return RenderOpacity?
function AutoHideState:_render_opacity()
    local context = self.context
    local render_object = context and context:first_render_object()
    if render_object and std.isinstance(render_object, RenderOpacity) then
        return render_object
    end
    return nil
end

function AutoHideState:_apply_render_state()
    local render_object = self:_render_opacity()
    if render_object == nil then
        return
    end
    render_object:set_opacity(self.opacity)
    render_object:set_hidden(self.hidden)
end

---@class player._AutoHidePolicyTarget: State
---@field keep_auto_hide_visible?   fun(self: self): boolean
---@field refresh_hover_visibility? fun(self: self)

---@return _AutoHidePolicyTarget[]
function AutoHideState:_policy_targets()
    local context = self.context
    local cache = self._policy_cache
    if cache == nil then
        cache = {}
        self._policy_cache = cache
        if context and context.owner then
            context.owner:_register_tree_cache(cache)
        end
    end
    if cache.value == nil or context ~= cache.value.context then
        local elements = {}
        ---@param element Element
        local function visit(element)
            if element.state then
                elements[#elements + 1] = element.state
            end
            for _, child in ipairs(element:element_children()) do
                visit(child)
            end
        end
        if context then
            visit(context)
        end
        cache.value = { context = context, elements = elements }
    end
    return cache.value.elements
end

---@return boolean
function AutoHideState:_child_requests_visibility()
    local widget = self.widget --[[@as AutoHide]]
    if widget and widget.controller:is_keep_visible() then
        return true
    end
    local render_object = self:_render_opacity()
    local owner = render_object and render_object.owner
    if owner and owner:has_pointer_capture(render_object) then
        return true
    end
    for _, state in ipairs(self:_policy_targets()) do
        if state and type(state.keep_auto_hide_visible) == 'function' and state:keep_auto_hide_visible() then
            return true
        end
    end
    return false
end

-- Retained children may own external hover resources. Notify only when the
-- visibility policy changes, before fading; keep ordinary input unchanged.
function AutoHideState:_notify_child_visibility()
    for _, state in ipairs(self:_policy_targets()) do
        if state ~= self then
            if state and type(state.refresh_hover_visibility) == 'function' then
                state:refresh_hover_visibility()
            end
        end
    end
end

---@param controller AnimationController
function AutoHideState:_fade_changed(controller)
    self.opacity = controller.value
    local render_object = self:_render_opacity()
    if render_object then
        render_object:set_opacity(self.opacity)
    end
    if controller.status == 'dismissed' and self.hidden == false
        and not (self.widget --[[@as AutoHide]]).controller.visible then
        self.hidden = true
        self:_apply_render_state()
        local owner = self.context and self.context.owner
        if owner and owner.render_owner then
            owner.render_owner:cancel_pointer()
        end
        local widget = self.widget --[[@as AutoHide]]
        if not widget.maintain_state and self:is_mounted() then
            self:set_state()
        end
    elseif controller.status == 'completed' then
        self.hidden = false
        self.opacity = 1
        self:_apply_render_state()
    end
end

function AutoHideState:_dispose_fade_controller()
    local controller = self._fade_controller
    if controller == nil then
        return
    end
    if self._fade_listener then
        controller:remove_listener(self._fade_listener)
    end
    controller:dispose()
    self._fade_controller = nil
    self._fade_listener = nil
end

---@return AnimationController?
function AutoHideState:_ensure_fade_controller()
    local widget = self.widget --[[@as AutoHide]]
    if widget.fade_duration <= 0 then
        self:_dispose_fade_controller()
        return nil
    end
    if self._fade_controller then
        return self._fade_controller
    end
    local context = self.context
    local owner = context and context.owner
    if owner == nil or owner.scheduler == nil then
        return nil
    end
    local controller = self:create_animation_controller({ duration = widget.fade_duration })
    local listener = function (animation)
        self:_fade_changed(animation)
    end
    controller:add_listener(listener)
    self._fade_controller = controller
    self._fade_listener = listener
    controller.value = self.opacity
    return controller
end

function AutoHideState:_finish_hidden()
    self.opacity = 0
    self.hidden = true
    local controller = self._fade_controller
    if controller and controller:is_animating() then
        controller:stop()
    end
    self:_apply_render_state()
    local owner = self.context and self.context.owner
    if owner and owner.render_owner then
        owner.render_owner:cancel_pointer()
    end
    local widget = self.widget --[[@as AutoHide]]
    if not widget.maintain_state and self:is_mounted() then
        self:set_state()
    end
end

---@param visible boolean?
function AutoHideState:_set_visibility(visible)
    local widget = self.widget --[[@as AutoHide]]
    self:_notify_child_visibility()
    if visible then
        self.hidden = false
        if self.opacity <= 0 then
            self.opacity = 0
        end
        self:_apply_render_state()
        if not self:is_mounted() then
            return
        end
        self:set_state()
        local controller = self:_ensure_fade_controller()
        if controller then
            controller:forward(self.opacity)
        else
            self.opacity = 1
            self:_apply_render_state()
        end
        return
    end

    if self.hidden then
        return
    end
    local controller = self:_ensure_fade_controller()
    if controller and self.opacity > 0 then
        controller:reverse(self.opacity)
    else
        self:_finish_hidden()
    end
end

---@return Ticker?
function AutoHideState:_ensure_ticker()
    if self._ticker then
        return self._ticker
    end
    local context = self.context
    local owner = context and context.owner
    if owner == nil or owner.scheduler == nil then
        return nil
    end
    ---@type Ticker?
    local created
    created = self:create_ticker(function (dt)
        local current_widget = self.widget --[[@as AutoHide]]
        if created == nil or self._ticker ~= created then
            return
        end
        if not current_widget.enabled or current_widget.timeout <= 0 or not current_widget.controller.visible then
            created:stop()
            return
        end
        if self:_child_requests_visibility() then
            self.elapsed = 0
            return
        end
        self.elapsed = self.elapsed + dt
        if self.elapsed >= current_widget.timeout then
            current_widget.controller:hide()
            created:stop()
        end
    end)
    self._ticker = created
    return created
end

function AutoHideState:_restart_timer()
    self.elapsed = 0
    local widget = self.widget --[[@as AutoHide]]
    if widget.enabled and widget.timeout > 0 and widget.controller.visible then
        local ticker = self:_ensure_ticker()
        if ticker then
            ticker:start()
        end
    elseif self._ticker then
        self._ticker:stop()
    end
end

---@param event    player.AutoHideEvent
---@param visible  boolean?
---@param x        number?
---@param y        number?
---@param viewport Rect?
function AutoHideState:_controller_event(event, visible, x, y, viewport)
    if event == 'keep_visible' then
        local widget = self.widget --[[@as AutoHide]]
        if widget.controller:is_keep_visible() then
            self.elapsed = 0
            if self._ticker then
                self._ticker:stop()
            end
            self:_set_visibility(true)
        else
            self:_restart_timer()
        end
        return
    end
    if event == 'leave' then
        local widget = self.widget --[[@as AutoHide]]
        if not widget.enabled or self:_child_requests_visibility() then
            return
        end
        if widget.bottom_hover or (widget.top_hover and widget.top_hover_enabled) then
            if widget.controller.visible then
                widget.controller:hide()
            end
            if self._ticker then
                self._ticker:stop()
            end
        end
        return
    end
    if event == 'activity' then
        local widget = self.widget --[[@as AutoHide]]
        if not widget.enabled then
            self:_restart_timer()
            if not widget.controller.visible then
                widget.controller:show()
            end
            return
        end
        if self:_child_requests_visibility() then
            self:_restart_timer()
            if not widget.controller.visible then
                widget.controller:show()
            end
            return
        end
        local in_hover_zone = true
        if (widget.bottom_hover or (widget.top_hover and widget.top_hover_enabled)) and x ~= nil
            and y ~= nil and viewport ~= nil then
            local in_viewport = y >= viewport.top and y < viewport.bottom
            local in_bottom_zone = widget.bottom_hover and y >= viewport.bottom - widget.hover_zone
            local in_top_zone = widget.top_hover and widget.top_hover_enabled
                and y >= viewport.top and y < viewport.top + widget.top_hover_zone
            in_hover_zone = in_viewport and (in_bottom_zone or in_top_zone)
        end
        if not in_hover_zone then
            if widget.controller.visible then
                widget.controller:hide()
            end
            if self._ticker then
                self._ticker:stop()
            end
            return
        end
        self:_restart_timer()
        if not widget.controller.visible then
            widget.controller:show()
        end
        return
    end
    self:_set_visibility(visible)
    if visible and self.widget.enabled and self.widget.timeout > 0 then
        local ticker = self:_ensure_ticker()
        if ticker then
            self.elapsed = 0
            ticker:start()
        end
    elseif self._ticker then
        self._ticker:stop()
    end
end

function AutoHideState:init_state()
    local widget = self.widget --[[@as AutoHide]]
    self.hidden = not widget.controller.visible
    self.opacity = self.hidden and 0 or 1
    self._remove_listener = widget.controller:add_listener(function (event, visible, x, y, viewport)
        self:_controller_event(event, visible, x, y, viewport)
    end)
    self:_restart_timer()
end

---@param old_widget AutoHide
function AutoHideState:did_update_widget(old_widget)
    local old = old_widget --[[@as AutoHide]]
    local widget = self.widget --[[@as AutoHide]]
    if old.controller ~= widget.controller then
        if self._remove_listener then
            self._remove_listener()
        end
        self._remove_listener = widget.controller:add_listener(function (event, visible, x, y, viewport)
            self:_controller_event(event, visible, x, y, viewport)
        end)
        local fade = self._fade_controller
        if fade and fade:is_animating() then
            fade:stop()
        end
        self.hidden = not widget.controller.visible
        self.opacity = self.hidden and 0 or 1
        if fade then
            fade.value = self.opacity
        end
        self:_notify_child_visibility()
        self:_apply_render_state()
        if self:is_mounted() then
            self:set_state()
        end
    end
    if old.fade_duration ~= widget.fade_duration then
        self:_dispose_fade_controller()
    end
    if old.enabled and not widget.enabled then
        if not widget.controller.visible then
            widget.controller:show()
        elseif self.hidden or self.opacity < 1 then
            local fade = self._fade_controller
            if fade and fade:is_animating() then
                fade:stop()
            end
            self.hidden = false
            self.opacity = 1
            if fade then
                fade.value = 1
            end
            self:_apply_render_state()
        end
    end
    self:_restart_timer()
end

function AutoHideState:dispose()
    self._policy_cache = nil
    if self._remove_listener then
        self._remove_listener()
        self._remove_listener = nil
    end
    if self._ticker then
        self._ticker:stop()
        self._ticker = nil
    end
    self:_dispose_fade_controller()
end

---@return Widget?
function AutoHideState:build()
    local widget = self.widget --[[@as AutoHide]]
    if self.hidden and not widget.maintain_state then
        return nil
    end
    return Opacity({
        opacity = self.opacity,
        hidden = self.hidden,
        child = AutoHideScope({
            controller = widget.controller,
            child = widget.child
        })
    })
end

---@return AutoHideState
function AutoHide:create_state()
    return AutoHideState()
end

M.AutoHideController = AutoHideController
M.AutoHideScope = AutoHideScope
M.AutoHide = AutoHide
M.AutoHideState = AutoHideState

return M
