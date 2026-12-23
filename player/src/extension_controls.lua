-- Fixed button cells and themed buttons for the player extension slots.
---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local render_object_mod = require 'src.render.render_object'
local render_flex_mod = require 'src.render.flex'
local layout_mod = require 'widgets'
local basic_mod = require 'material'
local localization_mod = require 'player.src.localizations'
local geometry = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local color_mod = require 'src.foundation.color'
local text_style_mod = require 'src.text.text_style'
local theme_mod = require 'player.src.theme'
local tooltip_mod = require 'player.src.tooltip'
local auto_hide_mod = require 'player.src.auto_hide'
local config_scope_mod = require 'config.src.scope'
local player_config_schema = require 'player.src.config_schema'

local ipairs = ipairs
local math = math
local max = math.max
local min = math.min
local floor = math.floor
local huge = math.huge

local StatelessWidget = widget_mod.StatelessWidget
local StatefulWidget = widget_mod.StatefulWidget
local MultiChildRenderObjectWidget = widget_mod.MultiChildRenderObjectWidget
local State = state_mod.State
local Widget = widget_mod.Widget
local RenderObject = render_object_mod.RenderObject
local RenderFlex = render_flex_mod.RenderFlex
local Row = layout_mod.Row
local Flexible = layout_mod.Flexible
local Container = layout_mod.Container
local ConstrainedBox = layout_mod.ConstrainedBox
local SizedBox = layout_mod.SizedBox
local Popover = layout_mod.Popover
local PopoverController = layout_mod.PopoverController
local Text = layout_mod.Text
local Constraints = constraints_mod.Constraints
local Color = color_mod.Color
local EdgeInsets = geometry.EdgeInsets
local Offset = geometry.Offset
local Size = geometry.Size
local TextStyle = text_style_mod.TextStyle
local PlayerTooltip = tooltip_mod.PlayerTooltip
local AutoHideScope = auto_hide_mod.AutoHideScope
local ConfigScope = config_scope_mod.ConfigScope
local ConfigWatch = config_scope_mod.ConfigWatch
local raise = std.raise

---@class player._PlayerControlBarOptions
---@field children Widget[]?
---@field key      any?

---@class player.PlayerControlBar: StatelessWidget
---@field children Widget[]
---@overload fun(options?: _PlayerControlBarOptions): self
local PlayerControlBar = std.class.new('PlayerControlBar', StatelessWidget)

---@param options _PlayerControlBarOptions?
function PlayerControlBar:__init(options)
    self.key = options and options.key
    self.children = {}
    for index, child in ipairs(options and options.children or {}) do
        if not std.isinstance(child, Widget) then
            raise(std.TypeError('PlayerControlBar.children must contain Widgets'))
        end
        self.children[index] = child
    end
end

---@return Widget[]
function PlayerControlBar:child_widgets()
    return self.children
end

---@return integer
function PlayerControlBar:control_count()
    return #self.children
end

---@param context Element
---@return Widget?
function PlayerControlBar:build(context)
    local role = theme_mod.PlayerTheme.role(context, 'side')
    local children = {}
    for index, child in ipairs(self.children) do
        children[index] = SizedBox({ width = role.cell_width, height = role.cell_height, child = child })
    end
    if #children == 0 then
        return SizedBox.shrink()
    end
    return Row({ children = children, spacing = role.spacing, main_axis_size = 'min', cross_alignment = 'center' })
end

---@class player._PlayerControlButtonOptions
---@field icon             string?
---@field on_click         fun()?
---@field on_right_click   fun()?
---@field on_shift_click   fun(button: PointerButton, event: PointerEvent?)?
---@field on_wheel         fun(delta: number)?
---@field soft_repeat      boolean?
---@field on_repeat        fun()?
---@field enabled          boolean?
---@field tooltip          string?
---@field disabled_tooltip string?
---@field role             PlayerControlRoleName?
---@field style            material.ButtonStyle?
---@field style_override   material.ButtonStyleOverride | material._ButtonStyleOverrideOptions?
---@field icon_size        number?
---@field icon_color       Color?
---@field key              any?

---@class player.PlayerControlButton: StatelessWidget
---@field icon             string
---@field on_click         fun()?
---@field on_right_click   fun()?
---@field on_shift_click   fun(button: PointerButton, event: PointerEvent?)?
---@field on_wheel         fun(delta: number)?
---@field soft_repeat      boolean
---@field on_repeat        fun()?
---@field enabled          boolean
---@field tooltip          string?
---@field disabled_tooltip string?
---@field role             PlayerControlRoleName
---@field style            material.ButtonStyle?
---@field style_override   material.ButtonStyleOverride | material._ButtonStyleOverrideOptions?
---@field icon_size        number?
---@field icon_color       Color?
---@overload fun(options?: _PlayerControlButtonOptions): self
local PlayerControlButton = std.class.new('PlayerControlButton', StatelessWidget)

---@param options _PlayerControlButtonOptions?
function PlayerControlButton:__init(options)
    options = options or {}
    self.key = options.key
    self.icon = options.icon or 'extension'
    self.on_click = options.on_click
    self.on_right_click = options.on_right_click
    self.on_shift_click = options.on_shift_click
    self.on_wheel = options.on_wheel
    self.soft_repeat = options.soft_repeat == true
    self.on_repeat = options.on_repeat
    self.enabled = options.enabled ~= false
    self.tooltip = options.tooltip
    self.disabled_tooltip = options.disabled_tooltip
    self.role = options.role or 'side'
    self.style = options.style
    self.style_override = options.style_override
    self.icon_size = options.icon_size
    self.icon_color = options.icon_color
end

---@param context Element
---@return Widget?
function PlayerControlButton:build(context)
    local role = theme_mod.PlayerTheme.role(context, self.role)
    local icon_color = self.icon_color or role.icon_color
    local icon_size = self.icon_size or role.icon_size
    local button = basic_mod.IconButton({
        icon = Container({
            alignment = Offset(0.5, 0.5),
            child = basic_mod.Icon(self.icon, { size = icon_size, color = icon_color })
        }),
        style = self.style or role.style,
        style_override = self.style_override,
        enabled = self.enabled,
        on_click = self.on_click,
        on_right_click = self.on_right_click,
        on_shift_click = self.on_shift_click,
        on_wheel = self.on_wheel,
        soft_repeat = self.soft_repeat,
        on_repeat = self.on_repeat
    })
    if self.tooltip or self.disabled_tooltip then
        return PlayerTooltip({
            child = button,
            text = self.tooltip,
            disabled_text = self.disabled_tooltip,
            enabled = self.enabled,
            style = role.tooltip_style
        })
    end
    return button
end

---@class player._PlayerExtensionPopupOptions
---@field children            Widget[]?
---@field icon                string?
---@field tooltip             string?
---@field trigger             PopoverTrigger?
---@field open_delay          number?
---@field close_delay         number?
---@field animation_duration  number?
---@field preferred_direction PopoverDirection?
---@field alignment           PopoverAlignment?
---@field gap                 number?
---@field slide_offset        number?
---@field group               string?
---@field role                PlayerControlRoleName?
---@field min_width           number?
---@field max_width           number?
---@field max_height          number?
---@field item_spacing        number?
---@field cross_alignment     ('start' | 'center' | 'end' | 'stretch')?
---@field key                 any?

---@param node RenderObject
---@return boolean
local function is_plain_max_row(node)
    if not std.isinstance(node, RenderFlex) then
        return false
    end
    local flex = node --[[@as RenderFlex]]
    if flex.direction ~= 'row' or flex.main_axis_size ~= 'max' then
        return false
    end
    for _, child in ipairs(flex._children) do
        if child.parent_data and (child.parent_data.flex or 0) > 0 then
            return false
        end
    end
    return true
end

---@class RenderPopupColumn: RenderObject
---@field spacing         number
---@field cross_alignment 'start' | 'center' | 'end' | 'stretch'
---@overload fun(spacing: number, cross_alignment: 'start' | 'center' | 'end' | 'stretch'): self
local RenderPopupColumn = std.class.new('RenderPopupColumn', RenderObject)

---@param spacing         number
---@param cross_alignment 'start' | 'center' | 'end' | 'stretch'
function RenderPopupColumn:__init(spacing, cross_alignment)
    RenderObject.__init(self)
    self.spacing = spacing or 0
    self.cross_alignment = cross_alignment or 'stretch'
end

---@param constraints Constraints
function RenderPopupColumn:__perform_layout(constraints)
    local children = self._children
    local count = #children
    if count == 0 then
        self.size = constraints:constrain_size(Size(0, 0))
        return
    end

    local max_w = constraints.max_width
    local min_w = constraints.min_width
    local max_child_w = 0
    for _, child in ipairs(children) do
        if is_plain_max_row(child) then
            child:layout(Constraints(0, huge, 0, huge), true)
            if max_w < huge and child.size.width > max_w then
                child:layout(Constraints(0, max_w, 0, huge), true)
            end
        else
            child:layout(Constraints(0, max_w, 0, huge), true)
        end
        max_child_w = max(max_child_w, child.size.width)
    end

    local content_w = max(min_w, min(max_w, max_child_w))
    local stretch = self.cross_alignment == 'stretch'
    local total_h = self.spacing * (count - 1)
    for _, child in ipairs(children) do
        if stretch and child.size.width ~= content_w then
            child:layout(Constraints(content_w, content_w, 0, huge), true)
        end
        total_h = total_h + child.size.height
    end

    self.size = constraints:constrain_size(Size(content_w, total_h))
    local own_w = self.size.width
    local y = 0
    for _, child in ipairs(children) do
        local x = 0
        if self.cross_alignment == 'center' then
            x = max(0, (own_w - child.size.width) * 0.5)
        elseif self.cross_alignment == 'end' then
            x = max(0, own_w - child.size.width)
        end
        child.parent_data.offset = Offset(x, y)
        y = y + child.size.height + self.spacing
    end
end

---@class PopupColumn: MultiChildRenderObjectWidget
---@field spacing         number
---@field cross_alignment 'start' | 'center' | 'end' | 'stretch'
---@overload fun(options: { children: Widget[], spacing?: number, cross_alignment?: 'start' | 'center' | 'end' | 'stretch' }): self
local PopupColumn = std.class.new('PopupColumn', MultiChildRenderObjectWidget)

---@param options { children: Widget[], spacing?: number, cross_alignment?: 'start' | 'center' | 'end' | 'stretch' }
function PopupColumn:__init(options)
    self.children = options.children or {}
    self.spacing = options.spacing or 0
    self.cross_alignment = options.cross_alignment or 'stretch'
end

---@return RenderPopupColumn
function PopupColumn:create_render_object()
    return RenderPopupColumn(self.spacing, self.cross_alignment)
end

---@param render_object RenderPopupColumn
function PopupColumn:update_render_object(render_object)
    if render_object.spacing ~= self.spacing or render_object.cross_alignment ~= self.cross_alignment then
        render_object.spacing = self.spacing
        render_object.cross_alignment = self.cross_alignment
        render_object:mark_needs_layout()
    end
end

---@class player._PlayerExtensionPopupRowOptions
---@field label           string
---@field trailing        Widget
---@field icon            string?
---@field role            PlayerControlRoleName?
---@field icon_size       number?
---@field font_size       number?
---@field text_style      TextStyle?
---@field min_width       number?
---@field min_height      number?
---@field spacing         number?
---@field cross_alignment ('start' | 'center' | 'end' | 'stretch')?
---@field key             any?

---@class player.PlayerExtensionPopupRow: StatelessWidget
---@field label           string
---@field trailing        Widget
---@field icon            string?
---@field role            PlayerControlRoleName
---@field icon_size       number?
---@field font_size       number?
---@field text_style      TextStyle?
---@field min_width       number
---@field min_height      number?
---@field spacing         number
---@field cross_alignment 'start' | 'center' | 'end' | 'stretch'
---@overload fun(options: _PlayerExtensionPopupRowOptions): self
local PlayerExtensionPopupRow = std.class.new('PlayerExtensionPopupRow', StatelessWidget)

---@param options _PlayerExtensionPopupRowOptions
function PlayerExtensionPopupRow:__init(options)
    if type(options) ~= 'table' or type(options.label) ~= 'string' then
        raise(std.TypeError('PlayerExtensionPopupRow requires a string label'))
    end
    if not std.isinstance(options.trailing, Widget) then
        raise(std.TypeError('PlayerExtensionPopupRow.trailing must be a Widget'))
    end
    self.key = options.key
    self.label = options.label
    self.trailing = options.trailing
    self.icon = options.icon
    self.role = options.role or 'side'
    self.icon_size = options.icon_size
    self.font_size = options.font_size
    self.text_style = options.text_style
    self.min_width = options.min_width ~= nil and options.min_width or 0
    self.min_height = options.min_height
    self.spacing = options.spacing ~= nil and options.spacing or 12
    self.cross_alignment = options.cross_alignment or 'center'
end

---@param context BuildContext
---@return Widget
function PlayerExtensionPopupRow:build(context)
    local theme_scope = theme_mod.PlayerTheme.maybe_of(context)
    local theme = theme_scope and theme_scope.data or nil
    local role = theme_mod.PlayerTheme.role(context, self.role)
    local icon_size = self.icon_size or max(14, floor(role.icon_size * 0.85 + 0.5))
    local base_font = theme and theme.time_font_size or 18
    local font_size = self.font_size or max(12, floor(base_font * 0.85 + 0.5))
    local label_color = theme and theme.title_color or role.icon_color
    local min_height = self.min_height or role.cell_height
    local label_style = self.text_style
        or TextStyle({
            font_size = font_size,
            color = label_color,
            wrap = false
        })

    local left_children = {}
    if self.icon ~= nil and self.icon ~= '' then
        left_children[#left_children + 1] = basic_mod.Icon(self.icon, {
            size = icon_size,
            color = role.icon_color
        })
    end
    left_children[#left_children + 1] = Text(self.label, {
        style = label_style
    })
    return ConstrainedBox({
        constraints = Constraints(self.min_width, huge, min_height, huge),
        child = Row({
            main_axis_size = 'min',
            main_alignment = 'space_between',
            spacing = self.spacing,
            cross_alignment = self.cross_alignment,
            children = {
                Flexible(Row({
                        main_axis_size = 'min',
                        cross_alignment = 'center',
                        spacing = 6,
                        children = left_children
                    }), { fit = 'loose' }),
                self.trailing
            }
        })
    })
end

---@class player.PlayerExtensionPopup: StatefulWidget
---@field children            Widget[]
---@field icon                string
---@field tooltip             string?
---@field trigger             PopoverTrigger?
---@field open_delay          number?
---@field close_delay         number?
---@field animation_duration  number?
---@field preferred_direction PopoverDirection
---@field alignment           PopoverAlignment
---@field gap                 number
---@field slide_offset        number
---@field group               string
---@field role                PlayerControlRoleName
---@field min_width           number
---@field max_width           number
---@field max_height          number
---@field item_spacing        number
---@field cross_alignment     'start' | 'center' | 'end' | 'stretch'
---@overload fun(options?: _PlayerExtensionPopupOptions): self
local PlayerExtensionPopup = std.class.new('PlayerExtensionPopup', StatefulWidget)

local DEFAULT_EXTENSION_POPUP_CONFIG = {
    trigger = 'hover_and_click',
    open_delay = 0.15,
    close_delay = 0.22,
    animation_duration = 0.14
}

---@param options _PlayerExtensionPopupOptions?
function PlayerExtensionPopup:__init(options)
    options = options or {}
    self.key = options.key
    self.children = {}
    for index, child in ipairs(options.children or {}) do
        if not std.isinstance(child, Widget) then
            raise(std.TypeError('PlayerExtensionPopup.children must contain Widgets'))
        end
        self.children[index] = child
    end
    self.icon = options.icon or 'extension'
    self.tooltip = options.tooltip
    self.trigger = options.trigger
    self.open_delay = options.open_delay
    self.close_delay = options.close_delay
    self.animation_duration = options.animation_duration
    self.preferred_direction = options.preferred_direction or 'top'
    self.alignment = options.alignment or 'center'
    self.gap = options.gap == nil and 8 or options.gap
    self.slide_offset = options.slide_offset == nil and 6 or options.slide_offset
    self.group = options.group or 'player.controls.extension_popup'
    self.role = options.role or 'side'
    self.min_width = options.min_width ~= nil and options.min_width or 120
    self.max_width = options.max_width ~= nil and options.max_width or 320
    self.max_height = options.max_height ~= nil and options.max_height or 300
    self.item_spacing = options.item_spacing ~= nil and options.item_spacing or 6
    self.cross_alignment = options.cross_alignment or 'stretch'
end

---@return Widget[]
function PlayerExtensionPopup:child_widgets()
    return self.children
end

---@return integer
function PlayerExtensionPopup:item_count()
    return #self.children
end

---@class player.PlayerExtensionPopupState: State
---@field widget                player.PlayerExtensionPopup
---@field private _controller   PopoverController
---@field private _keep_release (fun(): boolean)?
---@overload fun(): self
local PlayerExtensionPopupState = std.class.new('PlayerExtensionPopupState', State)

function PlayerExtensionPopupState:__init()
    std.super(PlayerExtensionPopupState, self, State).__init(self)
    self._controller = PopoverController(false)
    self._keep_release = nil
end

function PlayerExtensionPopupState:_release_keep_visible()
    if self._keep_release ~= nil then
        local release = self._keep_release
        self._keep_release = nil
        release()
    end
end

function PlayerExtensionPopupState:dispose()
    self:_release_keep_visible()
end

---@param context BuildContext
---@param store   config.ConfigStore?
---@return Widget
function PlayerExtensionPopupState:_build_popover(context, store)
    local widget = self.widget --[[@as player.PlayerExtensionPopup]]
    if #widget.children == 0 then
        return SizedBox.shrink()
    end
    local cfg = store ~= nil and player_config_schema.read_extension_popup(store, DEFAULT_EXTENSION_POPUP_CONFIG)
        or DEFAULT_EXTENSION_POPUP_CONFIG
    local trigger = widget.trigger or cfg.trigger
    local open_delay = widget.open_delay ~= nil and widget.open_delay or cfg.open_delay
    local close_delay = widget.close_delay ~= nil and widget.close_delay or cfg.close_delay
    local animation_duration = widget.animation_duration ~= nil and widget.animation_duration or cfg.animation_duration
    local role = theme_mod.PlayerTheme.role(context, widget.role)
    local auto_hide_ctrl = AutoHideScope.maybe_of(context)

    local trigger_button = basic_mod.IconButton({
        key = widget.key or 'player-extension-popup-trigger',
        icon = Container({
            alignment = Offset(0.5, 0.5),
            child = basic_mod.Icon(widget.icon, { size = role.icon_size, color = role.icon_color })
        }),
        style = role.style,
        on_click = function ()
            if trigger ~= 'hover' then
                self._controller:toggle()
            end
        end
    })
    if trigger == 'click' and widget.tooltip ~= '' then
        trigger_button = PlayerTooltip({
            child = trigger_button,
            text = widget.tooltip or localization_mod.PlayerLocalizations.translator(context)('controls.extensions'),
            style = role.tooltip_style
        })
    end

    local popup_surface = ConstrainedBox({
        constraints = Constraints(widget.min_width, widget.max_width, 0, widget.max_height),
        child = Container({
            color = Color.rgba(0x161D28E8),
            border_color = Color.rgba(0xFFFFFF2A),
            border_width = 1,
            radius = 10,
            padding = EdgeInsets.symmetric(10, 8),
            child = PopupColumn({
                children = widget.children,
                spacing = widget.item_spacing,
                cross_alignment = widget.cross_alignment
            })
        })
    })

    return Popover({
        controller = self._controller,
        child = trigger_button,
        content = popup_surface,
        trigger = trigger,
        open_delay = open_delay,
        close_delay = close_delay,
        preferred_direction = widget.preferred_direction,
        alignment = widget.alignment,
        gap = widget.gap,
        slide_offset = widget.slide_offset,
        animation_duration = animation_duration,
        barrier_dismissible = trigger == 'click',
        dismiss_on_escape = true,
        group = widget.group,
        on_open_changed = function (opened)
            if opened then
                if self._keep_release == nil and auto_hide_ctrl ~= nil then
                    self._keep_release = auto_hide_ctrl:acquire_keep_visible('extension_popup')
                end
            else
                self:_release_keep_visible()
            end
        end
    })
end

---@param context BuildContext
---@return Widget
function PlayerExtensionPopupState:build(context)
    local store = ConfigScope.maybe_of(context)
    if store ~= nil and store:has('player.controls.extension_popup_trigger') then
        return ConfigWatch({
            prefix = 'player.controls.extension_popup_',
            builder = function (active_store, _, watch_context)
                return self:_build_popover(watch_context, active_store)
            end
        })
    end
    return self:_build_popover(context, nil)
end

---@return player.PlayerExtensionPopupState
function PlayerExtensionPopup:create_state()
    return PlayerExtensionPopupState()
end

---@class mod.player.src.extension_controls
local M = {
    PlayerControlBar = PlayerControlBar,
    PlayerControlButton = PlayerControlButton,
    PlayerExtensionPopup = PlayerExtensionPopup,
    PlayerExtensionPopupRow = PlayerExtensionPopupRow,
    PlayerExtensionPopupState = PlayerExtensionPopupState
}

return M
