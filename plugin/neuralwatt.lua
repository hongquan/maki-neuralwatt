require("neuralwatt.provider")

local energy = require("neuralwatt.energy")
local ui = require("neuralwatt.ui")

energy.setup(ui.update)

maki.api.create_autocmd("TurnStart", {
  callback = function(event)
    if event.data and event.data.session_id then
      ui.turn_starting(event.data.session_id)
    end
  end,
})

maki.api.create_autocmd("TurnEnd", {
  callback = function(event)
    if event.data and event.data.session_id then
      ui.turn_finished(event.data.session_id)
      energy.request(event.data.session_id, true)
    end
  end,
})

maki.api.create_autocmd("ModelChanged", {
  callback = function(event)
    if event.data and event.data.session_id then
      ui.model_changed(event.data.session_id, event.data.model)
    end
  end,
})

maki.api.create_autocmd("SessionFocusChanged", {
  callback = function(event)
    if event.data and event.data.session_id then
      ui.session_focused(event.data.session_id)
    end
  end,
})

maki.api.create_autocmd("SessionEnd", {
  callback = function(event)
    if event.data and event.data.session_id then
      energy.clear(event.data.session_id)
      ui.clear(event.data.session_id)
    end
  end,
})

maki.api.register_command({
  name = "/energy",
  description = "Show NeuralWatt energy usage for this session",
  handler = ui.open,
})
