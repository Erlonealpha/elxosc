-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Define-time contribution entry point.
--
-- The old BindRegistry wrote directly into caller-owned Widgets.  R1 replaces
-- that mutation path with a sealed ContributionRegistry and a fresh-description
-- CompositionAssembler.  `bind()` is intentionally only a small DSL helper;
-- it does not know about Element, State, BuildContext or the host.

---@namespace elxosc
---@using elxosc
---@using elxosc.define

local std = require 'elxlibs.std'
local slot_mod = require 'define.src.slot'
local dependencies = require 'define.src.dependencies'
local modules_mod = require 'define.src.modules'

---@class mod.define.src.bind
local M = {}

M.SlotSpec = slot_mod.SlotSpec
M.SlotWrap = slot_mod.SlotWrap
M.Contribution = slot_mod.Contribution
M.ContributionRegistry = slot_mod.ContributionRegistry
M.CompositionAssembler = slot_mod.CompositionAssembler

---@class define.BindingTarget
---@field slot          string
---@field slot_version? integer
---@field build         BindingFactory

---@class define.DeferredBinding: SpecOptions
---@field targets?      BindingTarget[]
---@field slot?         string
---@field slot_version? integer
---@field build?        BindingFactory

---@param binding DeferredBinding
---@return BindingTarget[], SpecOptions
local function normalize(binding)
    local targets = binding.targets
    if targets == nil then
        targets = { { slot = binding.slot, slot_version = binding.slot_version, build = binding.build } }
    elseif binding.slot ~= nil or binding.slot_version ~= nil or binding.build ~= nil then
        std.raise(std.ValueError('bind: use either targets or slot + build'))
    end
    if type(targets) ~= 'table' or #targets == 0 then
        std.raise(std.ValueError('bind: expected non-empty targets'))
    end
    ---@cast targets BindingTarget[]
    local seen, normalized = {}, {}
    for index, target in ipairs(targets) do
        if type(target) ~= 'table' or type(target.build) ~= 'function' then
            std.raise(std.TypeError('bind: each target needs a build function'))
        end
        local id = target.slot
        if type(id) ~= 'string' or id == '' or id:find('%c') or seen[id]
            or (id:sub(1, 4) == 'ext.' and not modules_mod.split_name(id)) then
            std.raise(std.ValueError('bind: invalid or repeated target at index ' .. index))
        end
        if target.slot_version ~= nil and not dependencies.valid_major(target.slot_version) then
            std.raise(std.ValueError('bind: invalid slot_version for ' .. id))
        end
        for field in pairs(target) do
            if field ~= 'slot' and field ~= 'slot_version' and field ~= 'build' then
                std.raise(std.ValueError('bind: unexpected target field ' .. tostring(field)))
            end
        end
        normalized[index] = { slot = id, build = target.build, slot_version = target.slot_version or 1 }
        seen[id] = true
    end
    for index in pairs(targets) do
        if normalized[index] == nil then
            std.raise(std.ValueError('bind: expected a dense targets array'))
        end
    end
    if binding.widget ~= nil or binding.key ~= nil or (binding.op ~= nil and binding.op ~= 'append') then
        std.raise(std.ValueError('bind: deferred bindings only support append factories'))
    end
    local options = { op = 'append' }
    for field, value in pairs(binding) do
        if field ~= 'targets' and field ~= 'slot' and field ~= 'slot_version' and field ~= 'build' then
            options[field] = value
        end
    end
    return normalized, options
end

---@param registry ContributionRegistry
---@param slot_id  string | DeferredBinding
---@param widget   Widget?
---@param opts     SpecOptions?
---@param scope_id string?
function M.bind(registry, slot_id, widget, opts, scope_id)
    if type(slot_id) == 'table' then
        if widget ~= nil or opts ~= nil then
            std.raise(std.ValueError('bind: table form takes one argument'))
        end
        local targets, options = normalize(slot_id)
        return registry:add(assert(targets[1]).slot, nil, options, scope_id, targets)
    end
    return registry:add(slot_id, widget, opts, scope_id)
end

return M
