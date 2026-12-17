local provider = require("neuralwatt.provider")

local M = {}

local MIN_REQUEST_INTERVAL_MS = 5000
local MAX_ATTEMPTS = 3
local states = {}
local queue = {}
local worker_active = false
local last_request_at = 0
local on_update = nil

local function now_ms()
  local seconds, microseconds = maki.uv.gettimeofday()
  return seconds * 1000 + microseconds // 1000
end

local function number(value)
  if type(value) == "number" then
    return value
  end
  return nil
end

local function latest_turn(turns)
  local latest = nil
  local latest_created = nil
  for _, turn in ipairs(turns) do
    if type(turn) == "table" then
      if latest == nil then
        latest = turn
      end
      if type(turn.created_at) == "string" and (latest_created == nil or turn.created_at > latest_created) then
        latest = turn
        latest_created = turn.created_at
      end
    end
  end
  if latest_created == nil then
    latest = turns[#turns]
  end
  if type(latest) ~= "table" then
    return nil
  end
  return latest
end

function M.summarize(body)
  if type(body) ~= "table" or type(body.turns) ~= "table" then
    return nil, "NeuralWatt returned an invalid session response"
  end
  local reported = type(body.totals) == "table" and body.totals or {}
  local turns = {}
  for _, turn in ipairs(body.turns) do
    if type(turn) == "table" then
      table.insert(turns, turn)
    end
  end
  local sums = {
    energy_joules = 0,
    charged_energy_kwh = 0,
    cost_usd = 0,
    prompt_tokens = 0,
    cached_tokens = 0,
    completion_tokens = 0,
    total_tokens = 0,
  }
  local present = {
    energy_joules = false,
    charged_energy_kwh = false,
    cost_usd = false,
    prompt_tokens = false,
    cached_tokens = false,
    completion_tokens = false,
    total_tokens = false,
  }
  local measured = 0
  for _, turn in ipairs(turns) do
    for field, total in pairs(sums) do
      local value = number(turn[field])
      if value ~= nil then
        sums[field] = total + value
        present[field] = true
      end
    end
    if number(turn.energy_joules) ~= nil then
      measured = measured + 1
    end
  end
  local totals = { fetched_at = os.time() }
  for field, sum in pairs(sums) do
    totals[field] = number(reported[field])
    if totals[field] == nil and present[field] then
      totals[field] = sum
    end
  end
  totals.requests = number(reported.requests) or #turns
  totals.measured_requests = measured
  totals.session_id = body.session_id
  totals.period = body.period
  totals.turns = turns
  totals.latest = latest_turn(turns)
  return totals
end

function M.format_energy(joules)
  if type(joules) ~= "number" then
    return "unmeasured"
  end
  local magnitude = math.abs(joules)
  if magnitude >= 1000000 then
    return string.format("%.2f MJ", joules / 1000000)
  end
  if magnitude >= 1000 then
    return string.format("%.2f kJ", joules / 1000)
  end
  if magnitude >= 1 then
    return string.format("%.2f J", joules)
  end
  return string.format("%.3f J", joules)
end

function M.format_kwh(kwh)
  if type(kwh) ~= "number" then
    return "unmeasured"
  end
  return string.format("%.8g kWh", kwh)
end

function M.format_cost(cost)
  if type(cost) ~= "number" then
    return "unavailable"
  end
  return string.format("$%.8g", cost)
end

local function response_error(response)
  local status = response.status
  if status == 401 then
    return "NeuralWatt rejected the API key; run `maki auth login neuralwatt` or update NEURALWATT_API_KEY"
  end
  if status == 404 then
    return "No NeuralWatt usage has appeared for this session yet"
  end
  local decoded = maki.json.decode(response.body or "", { luanil = { object = true, array = true } })
  local message = nil
  if type(decoded) == "table" then
    if type(decoded.error) == "table" and type(decoded.error.message) == "string" then
      message = decoded.error.message
    elseif type(decoded.detail) == "string" then
      message = decoded.detail
    end
  end
  if message then
    return string.format("NeuralWatt usage request failed (HTTP %d): %s", status, message)
  end
  return string.format("NeuralWatt usage request failed (HTTP %d)", status)
end

local function encode_path(value)
  return (value:gsub("([^%w%-_%.~])", function(character)
    return string.format("%%%02X", string.byte(character))
  end))
end

local function wait_for_slot()
  local wait = MIN_REQUEST_INTERVAL_MS - (now_ms() - last_request_at)
  if wait > 0 then
    maki.async.sleep(wait)
  end
  last_request_at = now_ms()
end

local function fetch_once(session_id)
  local headers, err = provider.request_headers()
  if not headers then
    return nil, err
  end
  wait_for_slot()
  local url = provider.base_url() .. "/usage/sessions/" .. encode_path(session_id) .. "?limit=2000"
  local response, request_err = maki.net.request(url, {
    headers = headers,
    timeout = 30,
    retry = 0,
  })
  if not response then
    return nil, "NeuralWatt usage request failed: " .. tostring(request_err)
  end
  if response.status ~= 200 then
    local retry_after = tonumber(response.headers and response.headers["retry-after"] or "")
    return nil, response_error(response), response.status, retry_after
  end
  local body, decode_err = maki.json.decode(response.body, { luanil = { object = true, array = true } })
  if not body then
    return nil, "Could not decode NeuralWatt usage: " .. tostring(decode_err)
  end
  return M.summarize(body)
end

function M.fetch(session_id, expect_new, previous_request_id)
  local last_data = nil
  local last_error = nil
  for attempt = 1, MAX_ATTEMPTS do
    local data, err, status, retry_after = fetch_once(session_id)
    if data then
      local latest_id = data.latest and data.latest.request_id or nil
      data.stale = expect_new == true and (latest_id == nil or latest_id == previous_request_id)
      if not data.stale or attempt == MAX_ATTEMPTS then
        return data
      end
      last_data = data
    else
      last_error = err
      if status ~= 404 and status ~= 429 then
        return nil, err
      end
      if status == 404 and expect_new ~= true then
        return nil, err
      end
    end
    if attempt < MAX_ATTEMPTS then
      local delay = retry_after and retry_after * 1000 or attempt * 1000
      maki.async.sleep(delay)
    end
  end
  if last_data then
    return last_data
  end
  return nil, last_error or "NeuralWatt usage is temporarily unavailable"
end

local function notify(session_id, state)
  if not on_update then
    return
  end
  local ok, err = pcall(on_update, session_id, state)
  if not ok then
    maki.log.error("neuralwatt UI update failed: " .. tostring(err))
  end
end

local function process(job)
  local state = job.state
  if states[job.session_id] ~= state then
    return
  end
  state.queued = false
  state.job = nil
  state.loading = true
  local previous_request_id = state.data and state.data.latest and state.data.latest.request_id or nil
  local ok, data, err = pcall(M.fetch, job.session_id, job.expect_new, previous_request_id)
  if states[job.session_id] ~= state then
    return
  end
  state.loading = false
  if not ok then
    state.error = tostring(data)
  elseif data then
    state.data = data
    state.error = nil
  else
    state.error = err or "NeuralWatt usage is unavailable"
  end
  notify(job.session_id, state)
end

local function start_worker()
  if worker_active then
    return
  end
  worker_active = true
  maki.async.spawn(function()
    while #queue > 0 do
      process(table.remove(queue, 1))
    end
    worker_active = false
  end)
end

function M.setup(callback)
  on_update = callback
end

function M.get(session_id)
  local state = states[session_id]
  if not state then
    state = {}
    states[session_id] = state
  end
  return state
end

function M.request(session_id, expect_new)
  if type(session_id) ~= "string" or session_id == "" then
    return
  end
  local state = M.get(session_id)
  state.error = nil
  if state.queued then
    state.job.expect_new = state.job.expect_new or expect_new == true
  else
    local job = {
      session_id = session_id,
      state = state,
      expect_new = expect_new == true,
    }
    state.queued = true
    state.job = job
    table.insert(queue, job)
    start_worker()
  end
  notify(session_id, state)
end

function M.clear(session_id)
  states[session_id] = nil
end

return M
