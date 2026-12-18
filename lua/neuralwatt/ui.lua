local energy = require("neuralwatt.energy")

local M = {}

local SEGMENT_ID = "energy"
local RECENT_TURNS = 10
local PROVIDER_SLUG = "neuralwatt"
local board = nil
local current_provider = {}
local switch_pending = {}

local function format_tokens(value)
  if type(value) ~= "number" then
    return "unavailable"
  end
  return string.format("%d", value)
end

local function format_duration(seconds)
  if type(seconds) ~= "number" then
    return "unavailable"
  end
  return string.format("%.2f s", seconds)
end

local function turn_kwh(turn)
  if type(turn.energy_kwh) == "number" then
    return turn.energy_kwh
  end
  if type(turn.energy_joules) == "number" then
    return turn.energy_joules / 3600000
  end
  return nil
end

function M.status_text(state)
  local data = state.data
  if data then
    local latest = data.latest and data.latest.energy_joules or nil
    local text = "NW⚡ " .. energy.format_energy(latest) .. " | Σ " .. energy.format_energy(data.energy_joules)
    if data.stale then
      text = text .. " ..."
    end
    return text
  end
  if state.loading or state.queued then
    return "NW energy ..."
  end
  if state.error then
    return "NW energy unavailable"
  end
  return nil
end

function M.detail_lines(state)
  local lines = {}
  if state.loading or state.queued then
    table.insert(lines, "Refreshing NeuralWatt usage...")
    table.insert(lines, "")
  end
  if state.error then
    table.insert(lines, state.error)
    if not state.data then
      table.insert(lines, "")
      table.insert(lines, "Press r to retry.")
      return lines
    end
    table.insert(lines, "")
  end
  local data = state.data
  if not data then
    table.insert(lines, "No NeuralWatt usage loaded. Press r to refresh.")
    return lines
  end
  table.insert(lines, "Session: " .. tostring(data.session_id or "unknown"))
  table.insert(lines, "Consumed: " .. energy.format_energy(data.energy_joules) .. " (" .. energy.format_kwh(turn_kwh(data)) .. ")")
  table.insert(lines, "Charged energy: " .. energy.format_kwh(data.charged_energy_kwh))
  table.insert(lines, "Charged cost: " .. energy.format_cost(data.cost_usd))
  table.insert(lines, string.format("Requests: %d (%d with measured energy)", data.requests or 0, data.measured_requests or 0))
  table.insert(lines, "Tokens: " .. format_tokens(data.total_tokens))
  table.insert(lines, "  Prompt: " .. format_tokens(data.prompt_tokens) .. " (" .. format_tokens(data.cached_tokens) .. " cached)")
  table.insert(lines, "  Completion: " .. format_tokens(data.completion_tokens))
  if data.stale then
    table.insert(lines, "")
    table.insert(lines, "The latest turn has not appeared yet. Press r to retry.")
  end
  table.insert(lines, "")
  table.insert(lines, "Recent turns:")
  if #data.turns == 0 then
    table.insert(lines, "  No turns reported.")
    return lines
  end
  local first = math.max(1, #data.turns - RECENT_TURNS + 1)
  for index = #data.turns, first, -1 do
    local turn = data.turns[index]
    local model = type(turn.requested_model) == "string" and turn.requested_model or tostring(turn.model or "unknown")
    table.insert(lines, string.format("Turn %d · %s", index, model))
    local details = "  " .. energy.format_energy(turn.energy_joules) .. " (" .. energy.format_kwh(turn_kwh(turn)) .. ")"
    details = details .. " · " .. format_duration(turn.duration_seconds) .. " · " .. energy.format_cost(turn.cost_usd)
    table.insert(lines, details)
    table.insert(lines, "  Tokens: " .. format_tokens(turn.total_tokens) .. " · charged " .. energy.format_kwh(turn.charged_energy_kwh))
  end
  return lines
end

local function provider_from_spec(spec)
  if type(spec) ~= "string" then
    return nil
  end
  local slug = spec:match("^([^/]+)/")
  if slug == nil or slug == "" then
    return nil
  end
  return slug
end

local function session_provider(session_id)
  if type(session_id) ~= "string" or session_id == "" then
    return nil
  end
  local ok, snapshot = pcall(maki.session.read, { session = session_id })
  if not ok then
    return nil
  end
  local model = type(snapshot) == "table" and snapshot.model or nil
  return provider_from_spec(model)
end

local function preferred_provider(session_id)
  if current_provider[session_id] ~= nil then
    return current_provider[session_id]
  end
  return session_provider(session_id)
end

local function using_neuralwatt(session_id)
  if switch_pending[session_id] then
    return true
  end
  return preferred_provider(session_id) == PROVIDER_SLUG
end

local function publish(session_id, state, respect_provider)
  if respect_provider and not using_neuralwatt(session_id) then
    maki.ui.status_segment({ id = SEGMENT_ID, session = session_id, remove = true })
    return
  end
  local text = M.status_text(state)
  if text then
    maki.ui.status_segment({ id = SEGMENT_ID, session = session_id, text = text })
  else
    maki.ui.status_segment({ id = SEGMENT_ID, session = session_id, remove = true })
  end
end

local function render()
  if board then
    board.buf:set_lines(M.detail_lines(board.state))
  end
end

function M.update(session_id, state)
  publish(session_id, state, true)
  if board and board.session_id == session_id then
    board.state = state
    render()
  end
end

function M.clear(session_id)
  maki.ui.status_segment({ id = SEGMENT_ID, session = session_id, remove = true })
  current_provider[session_id] = nil
  switch_pending[session_id] = nil
  if board and board.session_id == session_id then
    board = nil
  end
end

function M.model_changed(session_id, model)
  if type(session_id) ~= "string" or session_id == "" then
    return
  end
  local spec = type(model) == "table" and model.spec or model
  local slug = provider_from_spec(spec) or (type(model) == "table" and model.provider or nil)
  if slug == nil then
    switch_pending[session_id] = nil
    current_provider[session_id] = nil
    if energy.get(session_id).data == nil then
      maki.ui.status_segment({ id = SEGMENT_ID, session = session_id, remove = true })
    end
    return
  end
  current_provider[session_id] = slug
  switch_pending[session_id] = nil
  publish(session_id, energy.get(session_id), false)
end

function M.session_focused(session_id)
  if type(session_id) ~= "string" or session_id == "" then
    return
  end
  current_provider[session_id] = session_provider(session_id)
  publish(session_id, energy.get(session_id), true)
end

function M.turn_starting(session_id)
  if type(session_id) ~= "string" or session_id == "" then
    return
  end
  switch_pending[session_id] = true
end

function M.turn_finished(session_id)
  if type(session_id) ~= "string" or session_id == "" then
    return
  end
  switch_pending[session_id] = nil
  local slug = session_provider(session_id)
  if slug ~= nil then
    current_provider[session_id] = slug
  end
  publish(session_id, energy.get(session_id), true)
end

function M.open()
  if board then
    return
  end
  local session_id, err = maki.session.current()
  if not session_id then
    maki.ui.flash(err or "No focused session")
    return
  end
  local state = energy.get(session_id)
  local buf = maki.ui.buf()
  local win = maki.ui.open_win(buf, {
    title = " NeuralWatt Energy ",
    width = "80%",
    height = "70%",
    border = "rounded",
    focus = true,
    session = session_id,
    footer = { { "r", "refresh" }, { "q/Esc", "close" } },
  })
  local current = {
    session_id = session_id,
    state = state,
    buf = buf,
    win = win,
  }
  board = current
  render()
  energy.request(session_id, false)
  while board == current do
    local event = win:recv(100)
    if not event or event.type == "close" then
      break
    end
    if event.type == "key" and (event.key == "q" or event.key == "<Esc>") then
      break
    end
    if event.type == "key" and event.key == "r" then
      energy.request(session_id, false)
    elseif event.type == "resize" then
      render()
    end
  end
  if board == current then
    board = nil
  end
  if win:is_open() then
    win:close()
  end
end

return M
