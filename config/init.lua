-- Public configuration core collector (data + management layers).
-- Zero mpv and zero UI/Widget dependencies.
---@namespace elxosc
---@using elxosc
---@using elxosc.config

local exports = require('export').new()

local export = exports.export

export('config', require 'config.src.schema')
export('config', require 'config.src.backend', true)
export('config', require 'config.src.registry', true)
export('config', require 'config.src.store', true)

---@class mod.config:
--- mod.config.src.schema,
--- mod.config.src.backend,
--- mod.config.src.registry,
--- mod.config.src.store
local M = exports.get('config')
return M
