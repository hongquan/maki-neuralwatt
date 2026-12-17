local th = require("maki.test_helpers")
local provider = require("neuralwatt.provider")
local energy = require("neuralwatt.energy")
local ui = require("neuralwatt.ui")

local case = th.case
local eq = th.eq
local has = th.has

local function model_fixture()
  return {
    id = "nw-large-flex",
    max_model_len = 1048560,
    architecture = {
      input_modalities = { "text", "image" },
      output_modalities = { "text" },
    },
    metadata = {
      pricing = {
        input_per_million = 2.0,
        output_per_million = 10.0,
        cached_input_per_million = 0.2,
        pricing_tbd = false,
      },
      capabilities = { reasoning = true },
      reasoning = {
        mandatory = false,
        default_enabled = true,
        supported_efforts = { "max", "high", "low", "none" },
      },
      limits = {
        max_context_length = 1048560,
        max_output_tokens = 8192,
      },
    },
  }
end

case("parses_neuralwatt_model_metadata", function()
  local row = provider.parse_model(model_fixture())
  eq(row.id, "nw-large-flex")
  eq(row.tier, "strong")
  eq(row.context_window, 1048560)
  eq(row.max_output_tokens, 8192)
  eq(row.supports_thinking, true)
  eq(row.supports_vision, true)
  eq(row.pricing.input, 2.0)
  eq(row.pricing.output, 10.0)
  eq(row.pricing.cache_read, 0.2)
  eq(row.effort.send_off, true)
  eq(#row.effort.supported, 4)
end)

case("drops_non_chat_models", function()
  local row = model_fixture()
  row.architecture.output_modalities = { "decisions" }
  eq(provider.parse_model(row), nil)
  row = model_fixture()
  row.metadata.capabilities.task = "decision"
  eq(provider.parse_model(row), nil)
end)

case("mandatory_reasoning_does_not_send_off", function()
  local row = model_fixture()
  row.metadata.reasoning.mandatory = true
  eq(provider.parse_model(row).effort.send_off, false)
end)

case("tbd_pricing_stays_unknown", function()
  local row = model_fixture()
  row.metadata.pricing.pricing_tbd = true
  eq(provider.parse_model(row).pricing, nil)
end)

case("sums_energy_without_confusing_null_and_zero", function()
  local data = energy.summarize({
    session_id = "session-1",
    totals = {},
    turns = {
      {
        request_id = "one",
        energy_joules = 10,
        energy_kwh = 10 / 3600000,
        charged_energy_kwh = 0.000001,
        cost_usd = 0.01,
        prompt_tokens = 10,
        cached_tokens = 4,
        completion_tokens = 5,
        total_tokens = 15,
      },
      {
        request_id = "two",
        cost_usd = 0,
        prompt_tokens = 5,
        cached_tokens = 0,
        completion_tokens = 2,
        total_tokens = 7,
      },
      {
        request_id = "three",
        energy_joules = 20,
        energy_kwh = 20 / 3600000,
        charged_energy_kwh = 0.000002,
        cost_usd = 0.02,
        prompt_tokens = 20,
        cached_tokens = 10,
        completion_tokens = 8,
        total_tokens = 28,
      },
    },
  })
  eq(data.energy_joules, 30)
  eq(data.measured_requests, 2)
  eq(data.requests, 3)
  eq(data.cost_usd, 0.03)
  eq(data.charged_energy_kwh, 0.000003)
  eq(data.prompt_tokens, 35)
  eq(data.cached_tokens, 14)
  eq(data.completion_tokens, 15)
  eq(data.total_tokens, 50)
  eq(data.latest.request_id, "three")
end)

case("reported_totals_win_over_turn_sums", function()
  local data = energy.summarize({
    totals = { energy_joules = 99, requests = 12 },
    turns = { { energy_joules = 1 } },
  })
  eq(data.energy_joules, 99)
  eq(data.requests, 12)
end)

case("unmeasured_energy_is_not_zero", function()
  local data = energy.summarize({ totals = {}, turns = { { cost_usd = 0 } } })
  eq(data.energy_joules, nil)
  eq(data.measured_requests, 0)
  eq(data.cost_usd, 0)
  eq(energy.format_energy(data.energy_joules), "unmeasured")
end)

case("latest_turn_uses_timestamp", function()
  local data = energy.summarize({
    turns = {
      { request_id = "new", created_at = "2026-12-17T12:00:00+00:00" },
      { request_id = "old", created_at = "2026-12-17T11:00:00+00:00" },
    },
  })
  eq(data.latest.request_id, "new")
end)

case("invalid_session_response_is_rejected", function()
  local data, err = energy.summarize({ totals = {} })
  eq(data, nil)
  has(err, "invalid session response")
end)

case("formats_energy_units", function()
  eq(energy.format_energy(0.25), "0.250 J")
  eq(energy.format_energy(5), "5.00 J")
  eq(energy.format_energy(5230), "5.23 kJ")
  eq(energy.format_energy(2500000), "2.50 MJ")
  eq(energy.format_cost(0), "$0")
end)

case("renders_status_and_stale_marker", function()
  local data = energy.summarize({
    totals = {},
    turns = { { request_id = "one", energy_joules = 5 } },
  })
  eq(ui.status_text({ data = data }), "NW 5.00 J | 5.00 J total")
  data.stale = true
  eq(ui.status_text({ data = data }), "NW 5.00 J | 5.00 J total ...")
  eq(ui.status_text({ loading = true }), "NW energy ...")
  eq(ui.status_text({ error = "failed" }), "NW energy unavailable")
end)

case("renders_detail_with_missing_energy", function()
  local data = energy.summarize({
    session_id = "session-1",
    totals = {},
    turns = { { requested_model = "nw-large", cost_usd = 0 } },
  })
  local lines = table.concat(ui.detail_lines({ data = data }), "\n")
  has(lines, "Session: session-1")
  has(lines, "unmeasured")
  has(lines, "$0")
end)

th.report()

if maki.uv.os_getenv("NEURALWATT_TEST_INTEGRATION") == "1" then
  local data, err = energy.fetch("session-1", false)
  eq(err, nil)
  assert(data, "integration response did not arrive")
  eq(data.session_id, "session-1")
  eq(data.energy_joules, 4.99)
  eq(data.latest.request_id, "request-1")
end
