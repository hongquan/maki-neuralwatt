-- Type-only stub for luau-lsp.
--
-- Maki resolves `require("neuralwatt.provider")` as lua/<name with dots as
-- slashes>.lua under the plugin's `lua/` directory, but luau-lsp treats a
-- require string as a literal path relative to the requiring file, so it
-- looks for lua/neuralwatt/neuralwatt.provider.lua and reports
-- "Unknown require" when it is missing.
--
-- Nothing under `lua/` is auto-loaded by Maki, and no code requires this
-- module name, so this file is never executed at runtime. It exists only to
-- satisfy luau-lsp's path check. Do not add code here.

return {}
