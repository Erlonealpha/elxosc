-- Complete static package inventory; no filesystem scan or incidental require order.
---@namespace elxosc
---@using elxosc
---@using elxosc.config

local exports = require('export').new()

local export = exports.export

---@class mod.config.package_catalog
local M = {}

export('config', require 'config')
export('config.backend', require 'config.src.backend')
export('config.registry', require 'config.src.registry')
export('config.schema', require 'config.src.schema')
export('config.scope', require 'config.src.scope')
export('config.settings', require 'config.src.settings')
export('config.store', require 'config.src.store')

---@return export.Package<export.Exports>[]
function M.collect()
    return exports.collect()
end

export('config.package_catalog', M)

return M
