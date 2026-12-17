local parse = require("maki.provider_parse")

local M = {}

local BASE_URL = "https://api.neuralwatt.com/v1"
local ENV_KEY = "NEURALWATT_API_KEY"
local ENV_BASE_URL = "NEURALWATT_BASE_URL"
local SLUG = "neuralwatt"
local current_base_url = nil
local current_authorization = nil

local function contains(values, wanted)
  for _, value in ipairs(type(values) == "table" and values or {}) do
    if value == wanted then
      return true
    end
  end
  return false
end

local function tier_of(id)
  if id:sub(1, 8) == "nw-large" then
    return "strong"
  end
  if id:sub(1, 8) == "nw-flash" then
    return "medium"
  end
  if id:sub(1, 8) == "nw-small" then
    return "weak"
  end
  return nil
end

local function pricing_of(pricing)
  if type(pricing) ~= "table" or pricing.pricing_tbd == true then
    return nil
  end
  local input = parse.as_f64(pricing.input_per_million)
  local output = parse.as_f64(pricing.output_per_million)
  if input == nil or output == nil then
    return nil
  end
  return {
    input = input,
    output = output,
    cache_read = parse.as_f64(pricing.cached_input_per_million) or 0,
    cache_write = 0,
  }
end

local function effort_of(reasoning)
  if type(reasoning) ~= "table" then
    return nil
  end
  local supported = {}
  for _, name in pairs(type(reasoning.supported_efforts) == "table" and reasoning.supported_efforts or {}) do
    if type(name) == "string" then
      table.insert(supported, name)
    end
  end
  if #supported == 0 then
    return nil
  end
  return {
    supported = supported,
    send_off = reasoning.default_enabled == true and reasoning.mandatory ~= true,
  }
end

function M.parse_model(model)
  if type(model) ~= "table" or type(model.id) ~= "string" or type(model.architecture) ~= "table" then
    return nil
  end
  if not contains(model.architecture.output_modalities, "text") then
    return nil
  end
  local metadata = type(model.metadata) == "table" and model.metadata or {}
  local capabilities = type(metadata.capabilities) == "table" and metadata.capabilities or {}
  if capabilities.task ~= nil then
    return nil
  end
  local limits = type(metadata.limits) == "table" and metadata.limits or {}
  local reasoning = metadata.reasoning
  return {
    id = model.id,
    tier = tier_of(model.id),
    context_window = parse.as_u32(limits.max_context_length) or parse.as_u32(model.max_model_len),
    max_output_tokens = parse.as_u32(limits.max_output_tokens),
    pricing = pricing_of(metadata.pricing),
    supports_thinking = capabilities.reasoning == true or type(reasoning) == "table",
    supports_vision = contains(model.architecture.input_modalities, "image"),
    effort = effort_of(reasoning),
  }
end

function M.parse_models(body)
  return parse.models(body, M.parse_model)
end

function M.base_url()
  return (current_base_url or maki.uv.os_getenv(ENV_BASE_URL) or BASE_URL):gsub("/+$", "")
end

local function environment_key()
  local raw = maki.uv.os_getenv(ENV_KEY)
  if not raw then
    return nil
  end
  local first = raw:match("^%s*([^,]+)") or raw
  first = first:match("^%s*(.-)%s*$")
  if first ~= "" then
    return first
  end
  return nil
end

local function saved_key()
  local state_dir = maki.env.state_dir()
  if not state_dir then
    return nil
  end
  local path = maki.fs.joinpath(state_dir, "auth", SLUG .. ".json")
  local text = maki.fs.read(path)
  if not text then
    return nil
  end
  local credentials = maki.json.decode(text, { luanil = { object = true, array = true } })
  if type(credentials) == "table" and type(credentials.api_key) == "string" and credentials.api_key ~= "" then
    return credentials.api_key
  end
  return nil
end

function M.request_headers()
  if current_authorization then
    return { authorization = current_authorization }
  end
  local key = environment_key() or saved_key()
  if not key then
    return nil, "NeuralWatt credentials not found; set NEURALWATT_API_KEY or run `maki auth login neuralwatt`"
  end
  return { authorization = "Bearer " .. key }
end

maki.provider.register({
  slug = SLUG,
  display_name = "NeuralWatt",
  codec = "openai",
  base_url = BASE_URL,
  api_key_env = ENV_KEY,
  default_model = "nw-large",
  family = "generic",
  max_output_tokens = false,
  models = {
    { prefixes = { "nw-large" }, tier = "strong", default = true },
    { prefixes = { "nw-flash" }, tier = "medium", default = true },
    { prefixes = { "nw-small" }, tier = "weak", default = true },
  },
  openai = {
    max_tokens_field = "max_completion_tokens",
    thinking = { dialect = "standard", requires_support = true },
  },
  session_id = { body_field = "user" },
  auth = function(ctx)
    current_base_url = ctx.base_url or BASE_URL
    current_authorization = ctx.headers.authorization
    return { headers = ctx.headers }
  end,
  list_models = function(ctx)
    current_base_url = ctx.base_url or BASE_URL
    current_authorization = ctx.headers.authorization
    local body, err = ctx.get_json("/models")
    if err then
      return nil, err
    end
    return M.parse_models(body)
  end,
})

return M
