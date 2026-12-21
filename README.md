# Driftlight

Private turn-based tactics + character-collecting game (dusk-toned, FFT-style) for friends. Godot 4.3, FFT-style 2.5D.
In-game currency only — no real money anywhere.

- Design doc: [docs/DESIGN.md](docs/DESIGN.md)
- Hosting the web build on the Windows VPS: [deploy/README.md](deploy/README.md)
- Every push to `main` runs the tests and publishes a fresh web build to the `web-build` branch.

## Play locally / edit

Install [Godot 4.3](https://godotengine.org/download/archive/4.3-stable/) (standard, not .NET),
open `project.godot`, press F5.

- **Towns (Lantern Harbor, then Gloamwell below B5F):** Labyrinth, Boss Gates (3 per town, relic rewards), Kindle Shrine, Roster & Team (tap a Lantern
  → Talents), Inn (heal for Gold), Market (supplies, gear, selling). Equip gear from Roster & Team → Gear.
- **Labyrinth (first person):** ▲/▼ to step, ◀/▶ to turn (or swipe the same way; WASD/arrows/QE on PC),
  M = full map. The orb shows danger (blue → yellow → red = fight soon). Red dots = FOEs.
- **Battles:** tap/click a blue tile to move, pick a skill, tap a red tile to aim, tap again (or
  Confirm) to cast. Drag to pan, pinch/scroll to zoom, ↺/↻ (or Q/E) to rotate, Space = end turn.
  "Auto" lets the AI play the current Lantern's turn; "Full Auto" plays every turn until switched
  off; 1×/2×/3× sets the speed. After each fight a battle report shows who did what.

## Layout

| Path | What |
|------|------|
| `data/*.json` | **All tweakable numbers**: characters, enemies, skills, stages (maps), labyrinth floors, items & shop, gear, talent trees, towns, banners/odds, rules & economy |
| `scripts/core/` | Combat rules, AI, gacha, save — pure logic, no scenes (runs headless) |
| `scripts/ui/`, `scenes/` | Screens and the 3D battle view |
| `tests/` | Automated tests (`test_*.gd`) |
| `tools/simulate.gd` | AI-vs-AI fight simulations + kindle odds simulation |
| `tools/sim_lab.gd` | Labyrinth balance: win rate, HP lost per fight, fights per trip, FOE win rate by team/level/gear |
| `tools/gen_placeholder_art.py` | Regenerates the placeholder sprites in `assets/sprites/` (replace any PNG with real art, same name) |
| `deploy/` | VPS hosting guide, IIS `web.config`, update script |

## Running tests and simulations (headless)

```sh
GODOT=/path/to/godot tools/test.sh
godot --headless --path . -s res://tools/simulate.gd -- --fights=40
godot --headless --path . -s res://tools/sim_lab.gd -- --dives=12 --team=4star
godot --headless --path . -s res://tools/simulate.gd -- --stage=ghals_spire --fights=20
```

On Windows use `Godot_v4.3-stable_win64_console.exe` in place of `godot`.

## Tweaking data

Edit the JSON in `data/`, then run the tests (`test_data.gd` catches typos such as a skill id
that doesn't exist or an enemy placed off the map) and the simulation to see the balance impact.
