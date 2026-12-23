-- Player styling, background edges and individual control composition.

---@namespace elxosc
---@using elxosc
---@using elxosc.player

local localization_mod = require 'player.src.localizations'
local geometry = require 'src.foundation.geometry'
local text_style_mod = require 'src.text.text_style'
local basic_widgets = require 'material'
local layout_widgets = require 'widgets'
local icon_map = require 'player.src.icon_map'
local tooltip_mod = require 'player.src.tooltip'
local color_mod = require 'src.foundation.color'
local painting_paint_mod = require 'src.painting.paint'
local path_mod = require 'src.painting.path'
local text_controls_mod = require 'player.src.text_controls'

local ipairs = ipairs
local math = math
local pairs = pairs

local Rect = geometry.Rect
local Offset = geometry.Offset
local EdgeInsets = geometry.EdgeInsets
local TextStyle = text_style_mod.TextStyle
local Container = layout_widgets.Container
local Positioned = layout_widgets.Positioned
local SizedBox = layout_widgets.SizedBox
local Stack = layout_widgets.Stack
local Column = layout_widgets.Column
local Text = basic_widgets.Text
local IconButton = basic_widgets.IconButton
local CustomPaint = basic_widgets.CustomPaint
local ButtonStyle = basic_widgets.ButtonStyle
local Icon = icon_map.icon
local PlayerTooltip = tooltip_mod.PlayerTooltip

local max = math.max
local min = math.min
local Color = color_mod.Color
local Paint = painting_paint_mod.Paint
local PaintStyle = painting_paint_mod.Style
local Path = path_mod.Path
local ColorTransparent = Color.rgba255(0, 0, 0, 0)
local ColorBlack = Color.rgba255(0, 0, 0, 255)
local PlayerHoverText = text_controls_mod.PlayerHoverText

---@class mod.player.src.visuals
local M = {}

---@class player._PlayerControlInteraction
---@field enabled                boolean?
---@field on_click               fun()?
---@field on_right_click         fun()?
---@field on_shift_click         fun(button: PointerButton)?
---@field on_wheel               fun(delta: number)?
---@field soft_repeat            boolean?
---@field on_repeat              fun()?
---@field hover_foreground_color Color?
---@field tooltip                string?
---@field disabled_tooltip       string?
---@field tooltip_bounds_width   number?
---@field tooltip_bounds_height  number?
---@field tooltip_anchor_left    number?
---@field tooltip_anchor_top     number?

local MPV_LOGO_LAYERS = {
    {
        color = Color.hex('#E5E5E5'),
        move = { 895, 10 },
        cubics = {
            { 401, 10, 0, 410, 0, 905 },
            { 0, 1399, 401, 1800, 895, 1800 },
            { 1390, 1800, 1790, 1399, 1790, 905 },
            { 1790, 410, 1390, 10, 895, 10 }
        }
    },
    {
        color = Color.hex('#672168'),
        move = { 925, 42 },
        cubics = {
            { 463, 42, 87, 418, 87, 880 },
            { 87, 1343, 463, 1718, 925, 1718 },
            { 1388, 1718, 1763, 1343, 1763, 880 },
            { 1763, 418, 1388, 42, 925, 42 }
        }
    },
    {
        color = Color.hex('#420143'),
        move = { 1605, 828 },
        cubics = {
            { 1605, 1175, 1324, 1456, 977, 1456 },
            { 631, 1456, 349, 1175, 349, 828 },
            { 349, 482, 631, 200, 977, 200 },
            { 1324, 200, 1605, 482, 1605, 828 }
        }
    },
    {
        color = Color.hex('#DDDBDD'),
        move = { 1296, 910 },
        cubics = {
            { 1296, 1131, 1117, 1310, 897, 1310 },
            { 676, 1310, 497, 1131, 497, 910 },
            { 497, 689, 676, 511, 897, 511 },
            { 1117, 511, 1296, 689, 1296, 910 }
        }
    },
    {
        color = Color.hex('#691F69'),
        move = { 762, 1113 },
        line = { 762, 708 },
        cubics = {
            { 881, 776, 1000, 843, 1119, 911 },
            { 1000, 978, 881, 1046, 762, 1113 }
        }
    }
}

---@param logo_size number
---@return Widget
local function mpv_logo(logo_size)
    return SizedBox({
        width = logo_size,
        height = logo_size,
        child = CustomPaint({
            draw = function (canvas, offset, size)
                local side = min(size.width, size.height)
                if side <= 0 then
                    return
                end
                local factor = side / 1800
                local origin_x = offset.x + (size.width - side) / 2
                local origin_y = offset.y + (size.height - side) / 2
                for _, layer in ipairs(MPV_LOGO_LAYERS) do
                    local path = Path():move_to(origin_x + layer.move[1] * factor, origin_y + layer.move[2] * factor)
                    if layer.line then
                        path:line_to(origin_x + layer.line[1] * factor, origin_y + layer.line[2] * factor)
                    end
                    for _, curve in ipairs(layer.cubics) do
                        path:cubic_to(
                            origin_x + curve[1] * factor, origin_y + curve[2] * factor, origin_x + curve[3] * factor,
                            origin_y + curve[4] * factor, origin_x + curve[5] * factor, origin_y + curve[6] * factor
                        )
                    end
                    path:close()
                    canvas:draw_path(path, Paint(layer.color))
                end
            end
        })
    })
end

---@param theme   PlayerThemeData
---@param _title  string?
---@param context BuildContext?
---@return Widget
local function idle_view(theme, _title, context)
    local tr = localization_mod.PlayerLocalizations.translator(context)
    return Container({
        alignment = Offset(0.5, 0.45),
        child = Column({
            main_alignment = 'center',
            cross_alignment = 'center',
            children = {
                mpv_logo(160),
                SizedBox({ height = 18 }),
                Text(tr('media.idle'), {
                    style = TextStyle({
                        font_size = theme.description_font_size,
                        color = theme.description_color,
                        outline_width = 1,
                        outline_color = ColorBlack,
                        align = 'center',
                        wrap = false
                    })
                })
            }
        })
    })
end
---@param theme   PlayerThemeData
---@param options _TextStyleOptions?
---@return TextStyle
local function text_style(theme, options)
    options = options or {}
    local values = {}
    for key, value in pairs(options) do
        values[key] = value
    end
    values.color = values.color or theme.title_color
    values.blur_radius = values.blur_radius == nil and 1 or values.blur_radius
    values.outline_width = values.outline_width == nil and 0.5 or values.outline_width
    values.outline_color = values.outline_color or ColorBlack
    return TextStyle(values)
end

---@param theme        PlayerThemeData
---@param color        Color
---@param border_color Color
---@param blur_radius  number
---@param top          boolean?
---@return Widget
local function panel(theme, color, border_color, blur_radius, top)
    return CustomPaint({
        draw = function (canvas, offset, size)
            -- ModernX uses a one-pixel edge box with a large blur. Painting a
            -- full opaque controller rectangle first creates an extra gray
            -- layer over the intended gradient.
            local border_width = top and theme.window_border_width or theme.controller_border_width
            -- Put the source outside the viewport, as ModernX does. Extend it
            -- horizontally so blurred corners cannot leave seams at the edges.
            local y = top and offset.y - 71 or offset.y + size.height
            local edge = Rect.from_ltwh(offset.x - border_width, y, size.width + border_width * 2, 1)
            local fill = Paint(color)
            fill.blur_radius = blur_radius
            canvas:draw_rect(edge, fill)
            local border = Paint(border_color, PaintStyle.STROKE, border_width)
            border.blur_radius = blur_radius
            canvas:draw_rect(edge, border)
        end
    })
end

---@param theme                  PlayerThemeData
---@param hover_foreground_color Color?
---@param foreground_color       Color?
---@return material.ButtonStyle
local function control_style(theme, hover_foreground_color, foreground_color)
    if hover_foreground_color == nil and foreground_color == nil then
        return theme:role('side').style
    end
    return theme:_role_button_style(foreground_color or theme.side_button_color, hover_foreground_color, true)
end

---@param theme           PlayerThemeData
---@param actions         HostActions
---@param name            string
---@param action_name     string?
---@param icon_name       ModernXIconName
---@param item_rect       Rect
---@param icon_size       number
---@param color           Color?
---@param custom_callback fun()?
---@param style           material.ButtonStyle?
---@param interaction     _PlayerControlInteraction?
---@return Widget
local function icon_control(
    theme, actions, name, action_name, icon_name, item_rect, icon_size, color, custom_callback, style, interaction
)
    interaction = interaction or {}
    local callback = custom_callback
    if callback == nil and action_name then
        callback = function ()
            actions[action_name](actions)
        end
    end
    local hitbox = Container({
        width = max(0, item_rect:width()),
        height = max(0, item_rect:height()),
        alignment = Offset(0.5, 0.5),
        child = Icon(icon_name, { size = icon_size, color = color })
    })
    local enabled = interaction.enabled ~= nil and interaction.enabled
        or (interaction.enabled == nil and (action_name == nil or actions:has(action_name)))
    local button = IconButton({
        key = 'player-' .. name,
        icon = hitbox,
        enabled = enabled,
        on_click = callback,
        on_right_click = interaction.on_right_click,
        on_shift_click = interaction.on_shift_click,
        on_wheel = interaction.on_wheel,
        soft_repeat = interaction.soft_repeat,
        on_repeat = interaction.on_repeat,
        style = style or control_style(theme, interaction.hover_foreground_color, color)
    })
    if interaction.tooltip or interaction.disabled_tooltip then
        return PlayerTooltip({
            child = button,
            text = interaction.tooltip,
            disabled_text = interaction.disabled_tooltip,
            enabled = enabled,
            bounds_width = interaction.tooltip_bounds_width,
            bounds_height = interaction.tooltip_bounds_height,
            anchor_left = interaction.tooltip_anchor_left or item_rect.left,
            anchor_top = interaction.tooltip_anchor_top or item_rect.top,
            anchor_width = item_rect:width(),
            anchor_height = item_rect:height()
        })
    end
    return button
end

---@param item_rect Rect
---@param child     Widget?
---@param key       string?
---@return Widget
local function positioned(item_rect, child, key)
    return Positioned({
        key = key,
        left = item_rect.left,
        top = item_rect.top,
        width = item_rect:width(),
        height = item_rect:height(),
        child = child
    })
end
---@param theme PlayerThemeData
---@param title string
---@return Widget
local function default_title_bar(theme, title)
    return Container({
        alignment = Offset(0, 0.5),
        child = PlayerHoverText({
            text = title,
            style = TextStyle({
                font_size = 19,
                color = theme.title_color,
                blur_radius = 1,
                outline_width = 0.5,
                outline_color = ColorBlack,
                wrap = false
            }),
            alignment = Offset(0, 0.5),
            hover_color = theme.hover_color,
            hover_shadow_color = theme.hover_glow_color,
            hover_shadow_radius = theme.button_glow_amount
        })
    })
end

---@param theme    PlayerThemeData
---@param actions  HostActions
---@return Widget
---@param snapshot PlayerSnapshot?
---@param slots    ShellPlacement[]
local function default_window_controls(theme, actions, snapshot, slots)
    local window_role = theme:role('window')
    ---@param name        string
    ---@param icon_name   ModernXIconName
    ---@param action_name string
    ---@param hover_color Color?
    ---@return Widget
    local function control(name, icon_name, action_name, hover_color)
        local item = Rect.from_ltwh(0, 0, window_role.cell_width, window_role.cell_height)
        local style = hover_color and window_role.style:merge({ hover_foreground_color = hover_color })
            or window_role.style
        return icon_control(
            theme, actions, name, action_name, icon_name, item, window_role.icon_size, window_role.icon_color, nil,
            style
        )
    end
    local children = {}
    for _, slot in ipairs(slots) do
        local name = slot.name
        local action = name == 'fullscreen' and 'toggle_fullscreen' or name
        ---@type ModernXIconName
        local icon = name == 'minimize' and 'minimize' or name == 'close' and 'close'
            or snapshot and snapshot:get('fullscreen') == true and 'fullscreen_exit' or 'fullscreen'
        local hover = name == 'close' and Color.hex('#E81123') or Color.hex('#53A4FC')
        children[#children + 1] = positioned(slot.bounds, control(name, icon, action, hover), name)
    end
    return Stack({ children = children })
end

-- Resolve only a placement's own content. A second layer can share its bounds
-- (for example a seek preview), without another copy of its coordinates.
---@param slots    ShellPlacement[]
---@param content  table<string, Widget>
---@param overlays table<string, Widget>?
---@return Widget[]
local function fill(slots, content, overlays)
    local children = {}
    for _, slot in ipairs(slots) do
        local name = slot.name
        if content[name] then
            children[#children + 1] = positioned(slot.bounds, content[name], 'shell-' .. name)
        end
        if overlays and overlays[name] then
            children[#children + 1] = positioned(slot.bounds, overlays[name], 'shell-overlay-' .. name)
        end
    end
    return children
end

M.fill = fill
M.idle_view = idle_view
M.text_style = text_style
M.panel = panel
M.control_style = control_style
M.icon_control = icon_control
M.positioned = positioned
M.default_title_bar = default_title_bar
M.default_window_controls = default_window_controls

return M
