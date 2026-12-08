---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local list_tile_mod = require 'src.material.list_tile'
local checkbox_mod = require 'src.material.checkbox'

local type = type
local raise = std.raise
local StatelessWidget = widget_mod.StatelessWidget
local ListTile = list_tile_mod.ListTile
local Checkbox = checkbox_mod.Checkbox

---@alias material.ListTileControlAffinity
--- | 'leading'
--- | 'trailing'

---@param value    boolean?
---@param tristate boolean
---@return boolean?
local function next_checkbox_value(value, tristate)
    if not tristate then
        return not value
    end
    if value == false then
        return true
    end
    if value == true then
        return nil
    end
    return false
end

---@class material._CheckboxListTileOptions
---@field value            boolean?
---@field tristate         boolean?
---@field on_changed       fun(value: boolean?)?
---@field title            string | Widget?
---@field subtitle         string | Widget?
---@field secondary        Widget?
---@field control_affinity material.ListTileControlAffinity?
---@field enabled          boolean?
---@field selected         boolean?
---@field dense            boolean?
---@field is_three_line    boolean?
---@field content_padding  EdgeInsets?
---@field active_color     Color?
---@field check_color      Color?
---@field key              any?

---@class material.CheckboxListTile: StatelessWidget
---@field value            boolean?
---@field tristate         boolean
---@field on_changed       fun(value: boolean?)?
---@field title            string | Widget?
---@field subtitle         string | Widget?
---@field secondary        Widget?
---@field control_affinity material.ListTileControlAffinity
---@field enabled          boolean
---@field selected         boolean
---@field dense            boolean?
---@field is_three_line    boolean
---@field content_padding  EdgeInsets?
---@field active_color     Color?
---@field check_color      Color?
---@overload fun(options: _CheckboxListTileOptions): self
local CheckboxListTile = std.class.new('CheckboxListTile', StatelessWidget)

---@param options _CheckboxListTileOptions
function CheckboxListTile:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('CheckboxListTile expects an options table'))
    end
    if options.tristate ~= nil and type(options.tristate) ~= 'boolean' then
        raise(std.TypeError('CheckboxListTile.tristate must be a boolean'))
    end
    local tristate = options.tristate == true
    if not tristate then
        if type(options.value) ~= 'boolean' then
            raise(std.TypeError('CheckboxListTile.value must be a boolean when tristate is false'))
        end
    elseif options.value ~= nil and type(options.value) ~= 'boolean' then
        raise(std.TypeError('CheckboxListTile.value must be a boolean or nil when tristate is true'))
    end
    if options.on_changed ~= nil and type(options.on_changed) ~= 'function' then
        raise(std.TypeError('CheckboxListTile.on_changed must be a function or nil'))
    end
    local affinity = options.control_affinity or 'trailing'
    if affinity ~= 'leading' and affinity ~= 'trailing' then
        raise(std.ValueError('CheckboxListTile.control_affinity must be leading or trailing'))
    end
    if options.enabled ~= nil and type(options.enabled) ~= 'boolean' then
        raise(std.TypeError('CheckboxListTile.enabled must be a boolean'))
    end
    self.key = options.key
    self.value = options.value
    self.tristate = tristate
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
    self.active_color = options.active_color
    self.check_color = options.check_color
end

---@return Widget
function CheckboxListTile:build()
    local enabled = self.enabled and self.on_changed ~= nil
    local control = Checkbox({
        value = self.value,
        tristate = self.tristate,
        enabled = enabled,
        interactive = false,
        active_color = self.active_color,
        check_color = self.check_color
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
                    self.on_changed(next_checkbox_value(self.value, self.tristate))
                end
            end or nil
    })
end

---@class mod.src.material.checkbox_list_tile
local M = {
    CheckboxListTile = CheckboxListTile
}

return M
