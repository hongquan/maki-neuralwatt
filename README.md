# maki-neuralwatt

A [Maki](https://maki.sh/) plugin for NeuralWatt models and per-session energy reporting.

- Discovers models, pricing, context limits, vision, and reasoning capabilities.
- Shows the latest and total session energy in the status bar.
- Provides an `/energy` dashboard with costs, tokens, and recent turns.

## Installation

Add the plugin to `~/.config/maki/init.lua`:

```lua
maki.pack.add({
  { src = "https://tangled.org/quan.hoabinh.vn/maki-neuralwatt", version = "main" },
})
```

Run `/reload` in Maki, then authenticate:

```sh
maki auth login neuralwatt
```

Alternatively, set `NEURALWATT_API_KEY` before starting Maki:

```sh
export NEURALWATT_API_KEY="your-api-key"
```

## Usage

Select a NeuralWatt model in Maki, or start with:

```sh
maki --model neuralwatt/nw-large
```

Energy usage refreshes after each turn:

![Session energy in the status bar](https://quan-images.b-cdn.net/app-screenshots/maki-neuralwatt/energy.png)

Run `/energy` to open the dashboard:

- `r`: refresh usage
- `q` or `Esc`: close

This plugin lets show the models that you requested for access personally (which *models.dev* cannot return).

![Preview models](https://quan-images.b-cdn.net/app-screenshots/maki-neuralwatt/personal-enabled-model.png)

`NEURALWATT_BASE_URL` can override the default API URL (`https://api.neuralwatt.com/v1`). Custom hosts must also be allowed in `plugin.toml`.

## Testing

Requires Python 3 and `maki` on `PATH`:

```sh
python3 tests/integration.py
```

The test uses a local HTTP server and does not contact NeuralWatt.
