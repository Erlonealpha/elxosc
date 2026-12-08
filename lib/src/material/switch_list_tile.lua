---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local list_tile_mod = require 'src.material.list_tile'
local switch_mod = require 'src.material.switch'

local type = type
local raise = std.raise
local StatelessWidget = widget_mod.StatelessWidget
local ListTile = list_tile_mod.ListTile
local Switch = switch_mod.Switch

---@class material._SwitchListTileOptions
---@field value                boolean
---@field on_changed           fun(value: boolean)?
---@field title                string | Widget?
---@field subtitle             string | Widget?
---@field secondary            Widget?
---@field control_affinity     material.ListTileControlAffinity?
---@field enabled              boolean?
---@field selected             boolean?
---@field dense                boolean?
---@field is_three_line        boolean?
---@field content_padding      EdgeInsets?
---@field active_track_color   Color?
---@field inactive_track_color Color?
---@field active_thumb_color   Color?
---@field inactive_thumb_color Color?
---@field key                  any?

---@class material.SwitchListTile: StatelessWidget
---@field value                boolean
---@field on_changed           fun(value: boolean)?
---@field title                string | Widget?
---@field subtitle             string | Widget?
---@field secondary            Widget?
---@field control_affinity     material.ListTileControlAffinity
---@field enabled              boolean
---@field selected             boolean
---@field dense                boolean?
---@field is_three_line        boolean
---@field content_padding      EdgeInsets?
---@field active_track_color   Color?
---@field inactive_track_color Color?
---@field active_thumb_color   Color?
---@field inactive_thumb_color Color?
---@overload fun(options: _SwitchListTileOptions): self
local SwitchListTile = std.class.new('SwitchListTile', StatelessWidget)

---@param options _SwitchListTileOptions
function SwitchListTile:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('SwitchListTile expects an options table'))
    end
    if type(options.value) ~= 'boolean' then
        raise(std.TypeError('SwitchListTile.value must be a boolean'))
    end
    if options.on_changed ~= nil and type(options.on_changed) ~= 'function' then
        raise(std.TypeError('SwitchListTile.on_changed must be a function or nil'))
    end
    local affinity = options.control_affinity or 'trailing'
    if affinity ~= 'leading' and affinity ~= 'trailing' then
        raise(std.ValueError('SwitchListTile.control_affinity must be leading or trailing'))
    end
    if options.enabled ~= nil and type(options.enabled) ~= 'boolean' then
        raise(std.TypeError('SwitchListTile.enabled must be a boolean'))
    end
    self.key = options.key
    self.value = options.value
    self.on_changed = options.on_changed
    self.title = options.title
    self.subtitle = options.subtitle
    self.secondary = options.secondary
    self.control_affinity = affinity
    self.enabled = options.enabled ~= nil and options.enabled or (options.on_changed ~= nil)
    self.selected = options.selected == true
    self.dense = options.dense
    self.is_three_line = options.is_three_line == true
    self.content_padding = options.content_padding
    self.active_track_color = options.active_track_color
    self.inactive_track_color = options.inactive_track_color
    self.active_thumb_color = options.active_thumb_color
    self.inactive_thumb_color = options.inactive_thumb_color
end

---@return Widget
function SwitchListTile:build()
    local enabled = self.enabled and self.on_changed ~= nil
    local control = Switch({
        value = self.value,
        enabled = enabled,
        interactive = false,
        active_track_color = self.active_track_color,
        inactive_track_color = self.inactive_track_color,
        active_thumb_color = self.active_thumb_color,
        inactive_thumb_color = self.inactive_thumb_color
    })
    local leading = self.control_affinity == 'leading' and control or self.secondary
    local trailing = self.control_affinity == 'trailing' and control or self.secondary
    return ListTile({
        leading = leading,
        title = self.title,
        subtitle = self.subtitle,
        trailing = trailing,
        enabled = enabled,
        selected = self.selected,
        dense = self.dense,
        is_three_line = self.is_three_line,
        content_padding = self.content_padding,
        on_tap = enabled
            and function ()
                if self.on_changed ~= nil then
                    self.on_changed(not self.value)
                end
            end or nil
    })
end

---@class mod.src.material.switch_list_tile
local M = {
    SwitchListTile = SwitchListTile
}

return M
