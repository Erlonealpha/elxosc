-- ModernX-oriented player layout and visual intent.

---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local text_style_mod = require 'src.text.text_style'
local button_style_mod = require 'src.material.button_style'
local widget_mod = require 'src.widgets.framework'

local math = math
local pairs = pairs
local type = type

local Color = color_mod.Color
local EdgeInsets = geometry_mod.EdgeInsets
local TextStyle = text_style_mod.TextStyle
local ButtonStyle = button_style_mod.ButtonStyle
local InheritedWidget = widget_mod.InheritedWidget
local raise = std.raise

local COLOR_TRANSPARENT = Color.rgba255(0, 0, 0, 0)
local DEFAULT_TOOLTIP_STYLE = TextStyle({
    font_size = 18,
    color = Color.rgba255(255, 255, 255),
    outline_width = 0.5,
    outline_color = Color.rgba255(0, 0, 0),
    blur_radius = 1,
    wrap = false
})

---@class mod.player.src.theme
local M = {}

---@alias player.PlayerControlRoleName
--- | 'side'
--- | 'middle'
--- | 'play'
--- | 'window'

---@class player.PlayerControlRole: std.object
---@field name          PlayerControlRoleName
---@field style         material.ButtonStyle
---@field icon_size     number
---@field icon_color    Color
---@field cell_width    number
---@field cell_height   number
---@field spacing       number
---@field tooltip_style TextStyle
---@overload fun(options: table): self
local PlayerControlRole = std.class.new('PlayerControlRole')

---@param options table
function PlayerControlRole:__init(options)
    self.name = options.name
    self.style = options.style
    self.icon_size = options.icon_size
    self.icon_color = options.icon_color
    self.cell_width = options.cell_width
    self.cell_height = options.cell_height
    self.spacing = options.spacing
    self.tooltip_style = options.tooltip_style
end

---@alias player.PlayerLayoutOption
--- | 'original'
--- | 'reduced'

---@alias player.PlayerWindowTopBarMode
--- | 'auto'
--- | 'yes'
--- | 'no'

---@alias player.PlayerJumpMode
--- | 'relative'
--- | 'absolute'

---@alias player.PlayerVolumeControlType
--- | 'linear'
--- | 'logarithmic'

---@alias player.PlayerChapterMarkerStyle
--- | 'triangle'
--- | 'bar'
--- | 'single-bar'
--- | 'gap'

---@param name  string
---@param value number?
---@return number
local function finite(name, value)
    if type(value) ~= 'number' or value ~= value or value == math.huge or value == -math.huge then
        raise(std.ValueError('PlayerThemeData.' .. name .. ' must be finite'))
    end
    return value
end

---@param name  string
---@param value number?
---@return number
local function non_negative(name, value)
    value = finite(name, value)
    if value < 0 then
        raise(std.ValueError('PlayerThemeData.' .. name .. ' must be non-negative'))
    end
    return value
end

---@param name  string
---@param value number?
---@return number
local function positive(name, value)
    value = finite(name, value)
    if value <= 0 then
        raise(std.ValueError('PlayerThemeData.' .. name .. ' must be positive'))
    end
    return value
end

---@param name  string
---@param value number?
---@return number
local function fraction(name, value)
    value = finite(name, value)
    if value < 0 or value > 1 then
        raise(std.ValueError('PlayerThemeData.' .. name .. ' must be between 0 and 1'))
    end
    return value
end

---@param name  string
---@param value boolean?
---@return boolean
local function boolean(name, value)
    if type(value) ~= 'boolean' then
        raise(std.TypeError('PlayerThemeData.' .. name .. ' must be a boolean'))
    end
    return value
end

---@param name  string
---@param value Color?
---@return Color
local function colour(name, value)
    if not dataclass.isinstance(value, Color) then
        raise(std.TypeError('PlayerThemeData.' .. name .. ' must be a Color'))
    end
    return value --[[@as Color]]
end

---@generic T
---@param value   T?
---@param default T
---@return std.NotNull<T>
local function pick(value, default)
    if value == nil then
        return default --[[@as std.NotNull<T>]]
    end
    return value
end

---@class player._PlayerThemeDataOptions
---@field layout_option                PlayerLayoutOption?
---@field window_top_bar               PlayerWindowTopBarMode?
---@field controller_height            number?
---@field window_bar_height            number?
---@field window_control_box_width     number?
---@field window_control_width         number?
---@field window_control_height        number?
---@field title_font_size              number?
---@field description_font_size        number?
---@field time_font_size               number?
---@field playpause_size               number?
---@field middle_button_size           number?
---@field side_button_size             number?
---@field side_button_cell_size        number?
---@field side_button_spacing          number?
---@field window_control_size          number?
---@field tooltip_style                TextStyle?
---@field seekbar_height               number?
---@field progress_bar_height          number?
---@field persistent_progress_height   number?
---@field volume_width                 number?
---@field thumbnail_border             number?                   physical pixels around the external preview
---@field thumbnail_border_radius      number?                   capped to the border padding
---@field thumbnail_border_color       Color?
---@field thumbnail_border_outline     Color?
---@field show_title                   boolean?
---@field show_description             boolean?
---@field show_chapter_title           boolean?
---@field volume_control               boolean?
---@field compact_mode                 boolean?
---@field jump_buttons                 boolean?
---@field chapter_skip_buttons         boolean?
---@field track_nextprev_buttons       boolean?
---@field info_button                  boolean?
---@field ontop_button                 boolean?
---@field screenshot_button            boolean?
---@field download_button              boolean?
---@field loop_button                  boolean?
---@field settings_button              boolean?
---@field persistent_progress          boolean?
---@field persistent_buffer            boolean?
---@field window_title                 boolean?
---@field window_controls              boolean?
---@field window_control_color         Color?
---@field controller_color             Color?
---@field controller_border_color      Color?
---@field controller_border_width      number?
---@field controller_blur_radius       number?
---@field window_color                 Color?
---@field window_border_color          Color?
---@field window_border_width          number?
---@field window_blur_radius           number?
---@field title_color                  Color?
---@field description_color            Color?
---@field time_color                   Color?
---@field chapter_color                Color?
---@field seekbar_track_color          Color?
---@field seekbar_buffer_color         Color?
---@field seekbar_progress_color       Color?
---@field side_button_color            Color?
---@field middle_button_color          Color?
---@field playpause_color              Color?
---@field volume_track_color           Color?
---@field volume_progress_color        Color?
---@field hover_color                  Color?
---@field pressed_color                Color?
---@field held_color                   Color?
---@field hover_glow_color             Color?
---@field button_glow_amount           number?
---@field hover_scale                  number?
---@field hover_handle_size            number?
---@field seekbar_hit_expand           number?
---@field volume_hit_expand            number?
---@field jump_amount                  number?
---@field jump_more_amount             number?
---@field jump_icon_number             boolean?
---@field jump_softrepeat              boolean?
---@field chapter_softrepeat           boolean?
---@field jump_mode                    PlayerJumpMode?
---@field seekbar_keyframes            boolean?
---@field mouse_seek_pause             boolean?
---@field show_chapter_markers         boolean?
---@field chapter_marker_style         PlayerChapterMarkerStyle?
---@field chapter_marker_color         Color?
---@field chapter_marker_current_color Color?
---@field seek_range_color             Color?
---@field volume_control_type          PlayerVolumeControlType?
---@field loop_in_pause                boolean?
---@field screenshot_flag              string?
---@field chapter_hover_title          boolean?
---@field chapter_hover_subtitle       boolean?
---@field time_format                  'dynamic' | 'fixed'?
---@field time_ms                      boolean?
---@field time_total                   boolean?
---@field unicode_minus                boolean?

---@class player.PlayerThemeData: std.object
---@field layout_option                PlayerLayoutOption
---@field window_top_bar               PlayerWindowTopBarMode
---@field controller_height            number
---@field window_bar_height            number
---@field window_control_box_width     number
---@field window_control_width         number
---@field window_control_height        number
---@field title_font_size              number
---@field description_font_size        number
---@field time_font_size               number
---@field playpause_size               number
---@field middle_button_size           number
---@field side_button_size             number
---@field side_button_cell_size        number
---@field side_button_spacing          number
---@field window_control_size          number
---@field tooltip_style                TextStyle
---@field seekbar_height               number
---@field progress_bar_height          number
---@field persistent_progress_height   number
---@field volume_width                 number
---@field thumbnail_border             number
---@field thumbnail_border_radius      number
---@field thumbnail_border_color       Color
---@field thumbnail_border_outline     Color
---@field show_title                   boolean
---@field show_description             boolean
---@field show_chapter_title           boolean
---@field volume_control               boolean
---@field compact_mode                 boolean
---@field jump_buttons                 boolean
---@field chapter_skip_buttons         boolean
---@field track_nextprev_buttons       boolean
---@field info_button                  boolean
---@field ontop_button                 boolean
---@field screenshot_button            boolean
---@field download_button              boolean
---@field loop_button                  boolean
---@field settings_button              boolean
---@field persistent_progress          boolean
---@field persistent_buffer            boolean
---@field window_title                 boolean
---@field window_controls              boolean
---@field window_control_color         Color
---@field controller_color             Color
---@field controller_border_color      Color
---@field controller_border_width      number
---@field controller_blur_radius       number
---@field window_color                 Color
---@field window_border_color          Color
---@field window_border_width          number
---@field window_blur_radius           number
---@field title_color                  Color
---@field description_color            Color
---@field time_color                   Color
---@field chapter_color                Color
---@field seekbar_track_color          Color
---@field seekbar_buffer_color         Color
---@field seekbar_progress_color       Color
---@field side_button_color            Color
---@field middle_button_color          Color
---@field playpause_color              Color
---@field volume_track_color           Color
---@field volume_progress_color        Color
---@field hover_color                  Color
---@field pressed_color                Color
---@field held_color                   Color
---@field hover_glow_color             Color
---@field button_glow_amount           number
---@field hover_scale                  number
---@field hover_handle_size            number
---@field seekbar_hit_expand           number
---@field volume_hit_expand            number
---@field jump_amount                  number
---@field jump_more_amount             number
---@field jump_icon_number             boolean
---@field jump_softrepeat              boolean
---@field chapter_softrepeat           boolean
---@field jump_mode                    PlayerJumpMode
---@field seekbar_keyframes            boolean
---@field mouse_seek_pause             boolean
---@field show_chapter_markers         boolean
---@field chapter_marker_style         PlayerChapterMarkerStyle
---@field chapter_marker_color         Color
---@field chapter_marker_current_color Color
---@field seek_range_color             Color
---@field volume_control_type          PlayerVolumeControlType
---@field loop_in_pause                boolean
---@field screenshot_flag              string
---@field chapter_hover_title          boolean
---@field chapter_hover_subtitle       boolean
---@field time_format                  'dynamic' | 'fixed'
---@field time_ms                      boolean
---@field time_total                   boolean
---@field unicode_minus                boolean
---@overload fun(options?: _PlayerThemeDataOptions): self
local PlayerThemeData = std.class.new('PlayerThemeData')

---@param options _PlayerThemeDataOptions?
function PlayerThemeData:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('PlayerThemeData expects an options table'))
    end

    self.layout_option = pick(options.layout_option, 'original')
    if self.layout_option ~= 'original' and self.layout_option ~= 'reduced' then
        raise(std.ValueError('PlayerThemeData.layout_option must be original or reduced'))
    end
    self.window_top_bar = pick(options.window_top_bar, 'auto')
    if self.window_top_bar ~= 'auto' and self.window_top_bar ~= 'yes' and self.window_top_bar ~= 'no' then
        raise(std.ValueError('PlayerThemeData.window_top_bar must be auto, yes or no'))
    end

    self.controller_height = positive('controller_height', pick(options.controller_height, 180))
    self.window_bar_height = positive('window_bar_height', pick(options.window_bar_height, 60))
    self.window_control_box_width = positive('window_control_box_width', pick(options.window_control_box_width, 138))
    self.window_control_width = positive('window_control_width', pick(options.window_control_width, 40))
    self.thumbnail_border = non_negative('thumbnail_border', pick(options.thumbnail_border, 1))
    self.thumbnail_border_radius = non_negative('thumbnail_border_radius', pick(options.thumbnail_border_radius, 5))
    self.thumbnail_border_color = colour(
        'thumbnail_border_color', pick(options.thumbnail_border_color, Color.rgba255(255, 255, 255))
    )
    self.thumbnail_border_outline = colour(
        'thumbnail_border_outline', pick(options.thumbnail_border_outline, Color.rgba255(0, 0, 0))
    )
    self.window_control_height = positive('window_control_height', pick(options.window_control_height, 30))
    self.title_font_size = positive('title_font_size', pick(options.title_font_size, 28))
    self.description_font_size = positive('description_font_size', pick(options.description_font_size, 19))
    self.time_font_size = positive('time_font_size', pick(options.time_font_size, 18))
    self.playpause_size = positive('playpause_size', pick(options.playpause_size, 30))
    self.middle_button_size = positive('middle_button_size', pick(options.middle_button_size, 24))
    self.side_button_size = positive('side_button_size', pick(options.side_button_size, 24))
    self.side_button_cell_size = positive('side_button_cell_size', pick(options.side_button_cell_size, 24))
    self.side_button_spacing = non_negative('side_button_spacing', pick(options.side_button_spacing, 21))
    self.window_control_size = positive('window_control_size', pick(options.window_control_size, 18))
    self.tooltip_style = pick(options.tooltip_style, DEFAULT_TOOLTIP_STYLE)
    if not std.isinstance(self.tooltip_style, TextStyle) then
        raise(std.TypeError('PlayerThemeData.tooltip_style must be a TextStyle'))
    end
    self.seekbar_height = positive('seekbar_height', pick(options.seekbar_height, 2))
    self.progress_bar_height = positive('progress_bar_height', pick(options.progress_bar_height, 16))
    self.persistent_progress_height = positive(
        'persistent_progress_height', pick(options.persistent_progress_height, 17)
    )
    self.volume_width = positive('volume_width', pick(options.volume_width, 80))
    self.controller_border_width = positive('controller_border_width', pick(options.controller_border_width, 100))
    self.window_border_width = positive('window_border_width', pick(options.window_border_width, 100))
    self.button_glow_amount = non_negative('button_glow_amount', pick(options.button_glow_amount, 5))
    self.hover_handle_size = fraction('hover_handle_size', pick(options.hover_handle_size, 1))
    self.seekbar_hit_expand = non_negative('seekbar_hit_expand', pick(options.seekbar_hit_expand, 6))
    self.volume_hit_expand = non_negative('volume_hit_expand', pick(options.volume_hit_expand, 6))
    self.jump_amount = positive('jump_amount', pick(options.jump_amount, 10))
    self.jump_more_amount = positive('jump_more_amount', pick(options.jump_more_amount, 60))
    self.jump_icon_number = boolean('jump_icon_number', pick(options.jump_icon_number, true))
    self.jump_softrepeat = boolean('jump_softrepeat', pick(options.jump_softrepeat, true))
    self.chapter_softrepeat = boolean('chapter_softrepeat', pick(options.chapter_softrepeat, false))

    self.show_title = boolean('show_title', pick(options.show_title, true))
    self.show_description = boolean('show_description', pick(options.show_description, true))
    self.show_chapter_title = boolean('show_chapter_title', pick(options.show_chapter_title, true))
    self.volume_control = boolean('volume_control', pick(options.volume_control, true))
    self.compact_mode = boolean('compact_mode', pick(options.compact_mode, true))
    self.jump_buttons = boolean('jump_buttons', pick(options.jump_buttons, true))
    self.chapter_skip_buttons = boolean('chapter_skip_buttons', pick(options.chapter_skip_buttons, true))
    self.track_nextprev_buttons = boolean('track_nextprev_buttons', pick(options.track_nextprev_buttons, true))
    self.info_button = boolean('info_button', pick(options.info_button, false))
    self.ontop_button = boolean('ontop_button', pick(options.ontop_button, true))
    self.screenshot_button = boolean('screenshot_button', pick(options.screenshot_button, false))
    self.download_button = boolean('download_button', pick(options.download_button, true))
    self.loop_button = boolean('loop_button', pick(options.loop_button, false))
    self.settings_button = boolean('settings_button', pick(options.settings_button, true))
    self.persistent_progress = boolean('persistent_progress', pick(options.persistent_progress, false))
    self.persistent_buffer = boolean('persistent_buffer', pick(options.persistent_buffer, false))
    self.seekbar_keyframes = boolean('seekbar_keyframes', pick(options.seekbar_keyframes, true))
    self.mouse_seek_pause = boolean('mouse_seek_pause', pick(options.mouse_seek_pause, true))
    self.show_chapter_markers = boolean('show_chapter_markers', pick(options.show_chapter_markers, true))
    self.window_title = boolean('window_title', pick(options.window_title, true))
    self.window_controls = boolean('window_controls', pick(options.window_controls, true))

    self.jump_mode = pick(options.jump_mode, 'relative')
    if self.jump_mode ~= 'relative' and self.jump_mode ~= 'absolute' then
        raise(std.ValueError('PlayerThemeData.jump_mode must be relative or absolute'))
    end
    self.chapter_marker_style = pick(options.chapter_marker_style, 'gap')
    if self.chapter_marker_style ~= 'triangle' and self.chapter_marker_style ~= 'bar'
        and self.chapter_marker_style ~= 'single-bar' and self.chapter_marker_style ~= 'gap' then
        raise(std.ValueError('PlayerThemeData.chapter_marker_style must be triangle, bar, single-bar or gap'))
    end
    self.volume_control_type = pick(options.volume_control_type, 'linear')
    if self.volume_control_type ~= 'linear' and self.volume_control_type ~= 'logarithmic' then
        raise(std.ValueError('PlayerThemeData.volume_control_type must be linear or logarithmic'))
    end
    self.time_format = pick(options.time_format, 'dynamic')
    if self.time_format ~= 'dynamic' and self.time_format ~= 'fixed' then
        raise(std.ValueError('PlayerThemeData.time_format must be dynamic or fixed'))
    end
    self.time_ms = boolean('time_ms', pick(options.time_ms, false))
    self.time_total = boolean('time_total', pick(options.time_total, true))
    self.unicode_minus = boolean('unicode_minus', pick(options.unicode_minus, false))
    self.loop_in_pause = boolean('loop_in_pause', pick(options.loop_in_pause, true))
    self.screenshot_flag = pick(options.screenshot_flag, 'subtitles')
    if type(self.screenshot_flag) ~= 'string' or self.screenshot_flag == '' then
        raise(std.TypeError('PlayerThemeData.screenshot_flag must be a non-empty string'))
    end
    self.chapter_hover_title = boolean('chapter_hover_title', pick(options.chapter_hover_title, false))
    self.chapter_hover_subtitle = boolean('chapter_hover_subtitle', pick(options.chapter_hover_subtitle, true))

    self.controller_color = colour('controller_color', pick(options.controller_color, Color.rgba255(0, 0, 0, 180)))
    self.controller_border_color = colour(
        'controller_border_color', pick(options.controller_border_color, Color.rgba255(0, 0, 0, 255))
    )
    self.controller_blur_radius = non_negative('controller_blur_radius', pick(options.controller_blur_radius, 75))
    self.window_color = colour('window_color', pick(options.window_color, Color.rgba255(0, 0, 0, 180)))
    self.window_border_color = colour(
        'window_border_color', pick(options.window_border_color, Color.rgba255(0, 0, 0, 255))
    )
    self.window_blur_radius = non_negative('window_blur_radius', pick(options.window_blur_radius, 75))
    self.window_control_color = colour('window_control_color', pick(options.window_control_color, Color.hex('#FFFFFF')))
    self.title_color = colour('title_color', pick(options.title_color, Color.hex('#FFFFFF')))
    self.description_color = colour('description_color', pick(options.description_color, Color.hex('#FFFFFF')))
    self.time_color = colour('time_color', pick(options.time_color, Color.hex('#FFFFFF')))
    self.chapter_color = colour('chapter_color', pick(options.chapter_color, Color.hex('#FFFFFF')))
    self.seekbar_track_color = colour(
        'seekbar_track_color', pick(options.seekbar_track_color, Color.rgba255(180, 180, 180, 95))
    )
    self.seekbar_buffer_color = colour(
        'seekbar_buffer_color', pick(options.seekbar_buffer_color, Color.rgba255(255, 255, 255, 140))
    )
    self.seekbar_progress_color = colour(
        'seekbar_progress_color', pick(options.seekbar_progress_color, Color.hex('#1D96F5'))
    )
    self.side_button_color = colour('side_button_color', pick(options.side_button_color, Color.hex('#FFFFFF')))
    self.middle_button_color = colour('middle_button_color', pick(options.middle_button_color, Color.hex('#FFFFFF')))
    self.playpause_color = colour('playpause_color', pick(options.playpause_color, Color.hex('#FFFFFF')))
    self.volume_track_color = colour('volume_track_color', pick(options.volume_track_color, Color.hex('#999999')))
    self.volume_progress_color = colour(
        'volume_progress_color', pick(options.volume_progress_color, Color.hex('#FFFFFF'))
    )
    self.hover_color = colour('hover_color', pick(options.hover_color, Color.hex('#FFFFFF')))
    self.pressed_color = colour('pressed_color', pick(options.pressed_color, Color.rgba255(153, 153, 153, 90)))
    self.held_color = colour('held_color', pick(options.held_color, Color.hex('#999999')))
    self.hover_glow_color = colour('hover_glow_color', pick(options.hover_glow_color, Color.hex('#FFFFFF')))
    self.chapter_marker_color = colour('chapter_marker_color', pick(options.chapter_marker_color, Color.hex('#1D96F5')))
    self.chapter_marker_current_color = colour(
        'chapter_marker_current_color', pick(options.chapter_marker_current_color, Color.hex('#9D96F5'))
    )
    self.seek_range_color = colour(
        'seek_range_color', pick(options.seek_range_color, Color.rgba255(255, 255, 255, 140))
    )
    self.hover_scale = positive('hover_scale', pick(options.hover_scale, 1.15))
end

---@param options _PlayerThemeDataOptions?
---@return PlayerThemeData
function PlayerThemeData:copy_with(options)
    local values = {}
    for key, value in pairs(self) do
        values[key] = value
    end
    for key, value in pairs(options or {}) do
        values[key] = value
    end
    return PlayerThemeData(values)
end

---@param foreground   Color
---@param hover_color  Color?
---@param glow_enabled boolean
---@return material.ButtonStyle
function PlayerThemeData:_role_button_style(foreground, hover_color, glow_enabled)
    local hover = hover_color or self.hover_color
    return ButtonStyle({
        background_color = COLOR_TRANSPARENT,
        hover_color = COLOR_TRANSPARENT,
        pressed_color = COLOR_TRANSPARENT,
        disabled_color = COLOR_TRANSPARENT,
        foreground_color = foreground,
        hover_foreground_color = hover,
        pressed_foreground_color = self.held_color,
        disabled_foreground_color = Color(foreground.r, foreground.g, foreground.b, foreground.a * 40 / 255),
        hover_shadow_color = glow_enabled and hover or nil,
        hover_shadow_radius = glow_enabled and self.button_glow_amount or 0,
        padding = EdgeInsets.zero(),
        radius = 0,
        hover_scale = glow_enabled and self.hover_scale or 1
    })
end

---@param role_name PlayerControlRoleName
---@return PlayerControlRole
function PlayerThemeData:role(role_name)
    if role_name == 'side' then
        return PlayerControlRole({
            name = 'side',
            style = self:_role_button_style(self.side_button_color, self.hover_color, true),
            icon_size = self.side_button_size,
            icon_color = self.side_button_color,
            cell_width = self.side_button_cell_size,
            cell_height = self.side_button_cell_size,
            spacing = self.side_button_spacing,
            tooltip_style = self.tooltip_style
        })
    end
    if role_name == 'middle' then
        return PlayerControlRole({
            name = 'middle',
            style = self:_role_button_style(self.middle_button_color, self.hover_color, true),
            icon_size = self.middle_button_size,
            icon_color = self.middle_button_color,
            cell_width = 30,
            cell_height = 24,
            spacing = 30,
            tooltip_style = self.tooltip_style
        })
    end
    if role_name == 'play' then
        return PlayerControlRole({
            name = 'play',
            style = self:_role_button_style(self.playpause_color, self.hover_color, true),
            icon_size = self.playpause_size,
            icon_color = self.playpause_color,
            cell_width = 45,
            cell_height = 45,
            spacing = 0,
            tooltip_style = self.tooltip_style
        })
    end
    if role_name == 'window' then
        return PlayerControlRole({
            name = 'window',
            style = self:_role_button_style(self.window_control_color, self.window_control_color, false),
            icon_size = self.window_control_size,
            icon_color = self.window_control_color,
            cell_width = self.window_control_width,
            cell_height = self.window_control_height,
            spacing = 4,
            tooltip_style = self.tooltip_style
        })
    end
    raise(std.ValueError('PlayerTheme.role expects side, middle, play or window'))
end

---@class player._PlayerThemeOptions
---@field data  PlayerThemeData
---@field child Widget?
---@field key   any?

---@class player.PlayerTheme: InheritedWidget
---@field data  PlayerThemeData
---@field child Widget?
---@overload fun(options: _PlayerThemeOptions): self
local PlayerTheme = std.class.new('PlayerTheme', InheritedWidget)
local PlayerThemeClass = PlayerTheme --[[@as std.class]]

---@param options _PlayerThemeOptions
function PlayerTheme:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('PlayerTheme expects an options table'))
    end
    self.key = options.key
    self.data = options.data or PlayerThemeData()
    self.child = options.child
    if not std.isinstance(self.data, PlayerThemeData) then
        raise(std.TypeError('PlayerTheme.data must be PlayerThemeData'))
    end
end

---@param old_widget PlayerTheme
---@return boolean
function PlayerTheme:update_should_notify(old_widget)
    return self.data ~= old_widget.data
end

---@param context BuildContext
---@return PlayerTheme
function PlayerTheme.of(context)
    local value = context:depend_on_inherited_widget_of_exact_type(PlayerThemeClass)
    if value == nil then
        raise(std.RuntimeError('no PlayerTheme ancestor was found'))
    end
    return value --[[@as PlayerTheme]]
end

---@param context BuildContext
---@return PlayerTheme?
function PlayerTheme.maybe_of(context)
    return context:depend_on_inherited_widget_of_exact_type(PlayerThemeClass) --[[@as PlayerTheme?]]
end

local DEFAULT_THEME_DATA = PlayerThemeData()

---@param context   BuildContext
---@param role_name PlayerControlRoleName?
---@return PlayerControlRole
function PlayerTheme.role(context, role_name)
    local scope = PlayerTheme.maybe_of(context)
    local data = scope and scope.data or DEFAULT_THEME_DATA
    return data:role(role_name or 'side')
end

M.PlayerThemeData = PlayerThemeData
M.PlayerTheme = PlayerTheme
M.PlayerControlRole = PlayerControlRole

return M
