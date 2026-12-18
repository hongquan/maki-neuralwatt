-- Type-only stub for luau-lsp.
--
-- `maki.provider_parse` is a module maki ships. At runtime Maki resolves
-- `require("maki.provider_parse")` from its bundled plugin directory. luau-lsp
-- resolves a require string as a literal path relative to the requiring file,
-- so it looks here and reports "Unknown require" when the file is missing.
--
-- This path is deliberately NOT the one Maki searches. Maki prefers a plugin's
-- own files over bundled ones, so a stub at lua/maki/provider_parse.lua would
-- shadow the real module and break runtime. Nothing at runtime requires the
-- name `neuralwatt.maki.provider_parse`, so this file is never executed.
--
-- Signatures mirror the `require("maki.provider_parse")` section of the maki
-- Lua API reference. Do not add code here.

export type Models = { [string]: any }

export type Pricing = {
	input: number,
	output: number,
	cache_write: number,
	cache_read: number,
}

local M = {}

--- A whole, non-negative number up to 2^64, or nil.
function M.as_u64(value: unknown): number?
	return nil
end

--- A whole, non-negative number that fits a u32, or nil.
function M.as_u32(value: unknown): number?
	return nil
end

--- A number, or nil.
function M.as_f64(value: unknown): number?
	return nil
end

--- A boolean, or nil.
function M.as_bool(value: unknown): boolean?
	return nil
end

--- A model row's pricing, converted from per-token to per-million-token
--- dollars. Nil unless both input and output are given. A missing cache price
--- is 0.
function M.pricing(
	input: number?,
	output: number?,
	cache_write: number?,
	cache_read: number?
): Pricing?
	return nil
end

--- Maps each body.data element through parse_row, drops nils, keeps the first
--- row per id, and sorts by id. Empty when data is not an array.
function M.models(body: unknown, parse_row: (unknown) -> any?): { any }
	return {}
end

return M
