# Driftlight Tactics (working title)

Private turn-based tactics + character-collecting game for friends. Godot 4.3, FFT-style 2.5D.
In-game currency only — no real money anywhere.

- Design doc: [docs/DESIGN.md](docs/DESIGN.md)

## Layout

| Path | What |
|------|------|
| `data/*.json` | **All tweakable numbers**: characters, enemies, skills, stages (maps), banners/odds, rules & economy |
| `scripts/core/` | Combat rules, AI, gacha, save — pure logic, no scenes (runs headless) |
| `scripts/ui/`, `scenes/` | Screens and the 3D battle view |
| `tests/` | Automated tests (`test_*.gd`) |
| `tools/simulate.gd` | AI-vs-AI fight simulations + kindle odds simulation |

## Running tests and simulations (headless)

```sh
GODOT=/path/to/godot tools/test.sh
godot --headless --path . -s res://tools/simulate.gd -- --fights=40
godot --headless --path . -s res://tools/simulate.gd -- --stage=ghals_spire --fights=20
```

On Windows use `Godot_v4.3-stable_win64_console.exe` in place of `godot`.

## Tweaking data

Edit the JSON in `data/`, then run the tests (`test_data.gd` catches typos such as a skill id
that doesn't exist or an enemy placed off the map) and the simulation to see the balance impact.
