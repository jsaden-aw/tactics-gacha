# Driftlight — Design Doc (v0.2)

*Private game for friends. Godot 4.3, FFT-style 2.5D (3D height-map
battlefields, 2D pixel sprites, 4-way rotatable isometric camera). Plays on desktop and phone (web build).*

All names, characters and the world below are original. All numbers live in `data/*.json`
and are meant to be tweaked.

---

## 1. World

**The Drift** is what's left of a continent that shattered long ago: hundreds of floating isles
hanging above an endless sea of grey mist called **the Hush**. Anything that falls into the Hush
is forgotten — people, cities, even names.

But some memories are too bright to fade. They crystallize as **driftlight shards**. A
**Kindler** (the player) can relight a shard and call back the hero it remembers, as a
**Lantern**: a living echo with their old skills, personality and grudges.

The Hush is rising. Mist creatures (**the Hollow**) climb onto the isles, led by Wardens of the
Hush who want the Drift to forget itself completely. The player gathers Lanterns, crosses the
isles by skyferry, and pushes the mist back one isle at a time.

Tone: hopeful adventure with a melancholy edge (lost memories), light banter between Lanterns.

**Mood / art direction: dusk.** Relaxed evening feel: warm low sun, long shadows, violet mist
below the isles, lanterns and driftlight shards glowing. Calm music. (Current placeholder art is
bright daytime; the art pass will move it to dusk.)

## 2. Combat rules

Turn-based, on a grid of square tiles that have **height** (0–6 levels). Individual turns, ordered
by **Initiative** (highest first), repeating in rounds.

### Turn economy (Dofus-style)
- **AP (Action Points)**, usually 6: spent on skills. Refilled each turn.
- **MP (Movement Points)**, usually 3–4: 1 MP per tile moved. Refilled each turn.
- AP and MP are separate: move-attack-move is allowed in any order.
- **Lock (zone of control):** leaving a tile adjacent to a living enemy costs **+1 MP**.
- **Jump:** each unit has a Jump stat; it can't step up or down more than Jump levels at once.
  Climbing costs no extra MP.
- Units can't pass through other units (allies included).

### Skills
Each skill has: AP cost, range (min–max), **line of sight** yes/no, **cast in straight line**
yes/no, area (single / cross / circle / line), element, power range (e.g. 12–16), optional
**cooldown** (turns) and effects (push, pull, status, heal, shield, teleport).

### Line of sight (3D)
A line is traced from the caster's eye (tile height + 1) to the target's center (tile height +
0.5). It is blocked if it passes through a tile whose ground is higher than the line at that
point, or through a tile holding another unit. So cliffs and pillars give real cover, and high
ground sees over low obstacles.

### Damage
```
base      = random(power_min..power_max) × (1 + attacker.Power / 100)
mitigated = base × 100 / (100 + target.Defense)
final     = mitigated × element × height × flank × crit × (1 − target resist%)
```
- **Elements:** Flame, Tide, Gale, Stone in a wheel — Tide > Flame > Gale > Stone > Tide.
  Radiant and Umbral beat each other. Advantage ×1.25, disadvantage ×0.75. Each unit has an
  attunement (its "defensive element") plus per-element resist %.
- **Height:** +10% per level the attacker stands above the target, −10% per level below
  (capped ±30%). Ranged skills get +1 max range when the caster is 2+ levels higher.
- **Flanking (facing):** a unit faces the direction of its last move/action. Hits from the
  side ×1.10, from behind ×1.25.
- **Crit:** base 5% (unit Crit stat adds to it), ×1.5.
- **Pushback:** pushed units slide tile by tile; hitting a wall, a cliff higher than 1 level or
  a unit stops them and deals **collision damage** (8 per tile not travelled). Being pushed off a
  ledge of 3+ levels deals fall damage (5 per level).
- Heals scale with Power but ignore defense.

### Statuses (first set)
Burn (damage at turn start), Slow (−MP), Root (MP = 0), Haste (+AP), Shield (absorbs damage),
Weaken (−25% damage dealt), Taunt (AI must target the taunter if it can).

### Victory
Defeat all enemies. Lose if all your Lanterns fall. Optional stage objectives for stars
(e.g. "win in 6 rounds", "no Lantern falls").

## 3. First roster

5 classes: **Vanguard** (tank, control), **Striker** (melee damage), **Marksman** (long range),
**Arcanist** (area magic), **Warden** (heal/support).

| ★ | Name | Class | Element | Signature |
|---|------|-------|---------|-----------|
| 5 | **Seren Vale** | Warden | Radiant | Dawnbreak: heals allies and burns enemies in an area |
| 5 | **Kaelo Thorne** | Striker | Umbral | Shadowstep: teleports behind a target, next hit is a backstab |
| 4 | **Brakka Stoneheart** | Vanguard | Stone | Shield Bash (push 2) and Bulwark (shield + taunt) |
| 4 | **Ilyse Marrow** | Arcanist | Tide | Undertow: pulls a target 2 tiles toward her |
| 4 | **Corvin Ashby** | Marksman | Gale | Longshot (range 3–9) and Pinning Arrow (root) |
| 4 | **Mira Flint** | Arcanist | Flame | Cinder Burst: area damage + burn |
| 3 | **Tamsin Reed** | Striker | Stone | Quake: hits all adjacent tiles |
| 3 | **Odo Brine** | Warden | Tide | Bubble: small shield on an ally |
| 3 | **Pell Harrow** | Marksman | Flame | Flare Shot: cheap ranged hit |

**Enemies (the Hollow):** Mist Hound (fast melee), Hollow Archer (ranged), Bog Shaman (heals
Hollow), Shard Golem (slow tank, pushes), Cinder Wisp (flame caster), and the first boss
**Mistwarden Ghal**.

## 4. Pulls ("Kindling") and pity

- Currency: **Glints**, earned only by playing. **No real money, no store, no purchase code
  anywhere.**
- 1 kindle = 100 Glints, 10 kindles = 1000 Glints.
- Earned: first clear of a stage 300, replays 40, daily first win 200, account level-up 200.
  New save starts with 2000 (20 kindles).

**Odds (shown in-game on the banner screen, together with your current pity counter):**

| Rarity | Base rate | Pity |
|--------|-----------|------|
| 5★ | 1.0% | Soft pity from kindle 50: +6% per kindle. Hard pity: guaranteed by kindle 70 |
| 4★ | 10% | Guaranteed at least one every 10 kindles |
| 3★ | rest | — |

- With pity, the effective ("consolidated") 5★ rate is **2.4%** (one every ~41 kindles on
  average; the soft-pity ramp means in practice never more than 66). `tools/simulate.gd`
  measures it over 100k kindles and the Kindle screen shows both numbers.
- **Featured banner:** a 5★ has a 50% chance to be the featured Lantern; if it isn't, the next
  5★ is guaranteed featured. Pity carries over between banners of the same type.
- **Duplicates** raise a Lantern's **Echo rank** (max 5): each rank +4% to HP/Power/Defense,
  rank 3 also −1 cooldown on the signature skill. Duplicates past rank 5 become 
  **Shards** (3★ 5, 4★ 20, 5★ 100) — 300 Shards buy any 5★ from the standard pool, so bad luck
  is capped.
- Kindle history is kept in the save and visible in-game.

## 5. Progression

- **Lantern level** 1–40, from XP earned in fights (all deployed Lanterns get XP).
  HP/Power/Defense grow 5% of base per level. AP/MP/Jump don't grow with level.
- **Echo rank** from duplicates (above).
- **Skill tiers** (later): spend materials dropped by stages to raise a skill's power.
- **Account level** from stage clears; unlocks campaign chapters and gives Glints.
- **Campaign:** chapters of 5–8 stages, each a handcrafted isle map with fixed enemies;
  3 stars per stage from objectives. Replays farm XP and Glints.
- Saves are local (in the browser on the web build) for now; co-op (below) will move them to a
  small server so your roster can join friends' sessions.

## 5b. Co-op (decided)

- **Mainly single player.** The campaign, pulls and progression are solo.
- **Co-op dungeons and raids with friends. No PvP.**
- **Co-op fights are bigger: up to 8 Lanterns in total**, on larger maps with more enemies
  (and big bosses in raids). The 8 slots are split between the players: 2 players bring 4 each,
  4 players bring 2 each. Each player controls their own Lanterns; turn order is shared.
- Needs a small online server. Plan: run it on the Windows VPS next to the Discord bot (accounts
  could log in with Discord). Single player keeps working offline.
- Co-op rewards: dungeon/raid-only materials and Glints, so it's worth playing together but never
  required.

## 5c. Game structure: town + labyrinth (decided, Etrian Odyssey-style)

**Lantern Harbor (town hub, menu-based, dusk):** Labyrinth gate, Story Isles (the campaign
stages), Kindle Shrine (summons), Inn (free full heal + revive), Market (sell materials for
Glints), Roster & Team.

**The Hush Labyrinth (below the isles):** floors going down into the mist, explored in
**first-person on a grid** (step forward/back, turn 90°). Swipe or buttons on the phone,
WASD/arrows on PC.
- **Auto-map:** the map draws itself as you walk (mini-map + full map). No manual drawing.
  Explored maps are kept forever.
- **Random encounters:** a danger meter fills with each step (blue → yellow → red); when it
  triggers, a fight starts. Fights use the normal tactical battle on a randomly generated small
  height-map arena themed to the floor.
- **FOEs:** strong enemies visible on the map that move one step each time you do. They patrol
  and chase you if they see you down a corridor. Avoid them early; beat them later for rare drops.
  They return on your next dive.
- **HP carries over** between fights during a dive. Fallen Lanterns stay down until the Inn.
  Healing springs on some floors restore HP once per dive.
- **Treasure chests** (one-time), **stairs** between floors. Any stairs tile works as a way
  back to town, and you can start a dive from any floor you've reached (shortcuts).
- **Wipe:** if the whole party falls, you're carried back to town and lose the materials
  gathered on that dive (XP is kept).

**Grinding loop (intended):** dive → fight → XP + material drops → sell materials at the Market
for Glints → kindle new Lanterns / level up → push deeper floors and FOEs. Story Isles stay as
hand-made set-piece fights. Later: materials also used for skill upgrades and gear.

## 5d. Gold, shop, talents, battle tools (decided)

- **Two currencies.** **Glints** = summoning only (story clears, daily win, account levels,
  chests, a few per labyrinth fight). **Gold** = everything else: earned from every fight and by
  selling materials at the Market; spent on shop items and talent resets.
- **Shop (Harbor Market → Buy):** labyrinth supplies — Mist Tonic (heal one 50%), Grand Tonic
  (heal team 40%), Revival Ember (revive at 30%), Ward Incense (30 steps without random fights),
  Return Lantern (warp home keeping the bag). Used from the Items button in the labyrinth.
- **Talents:** every class has a tree of 3 branches × 3 tiers (`data/talents.json`). 1 point every
  2 levels (20 at level 40, trees hold 24, so you have to choose). Tier 2 opens after 3 points,
  tier 3 after 6. Effects: stats, damage/heal %, range, opening shields, regen, longer statuses,
  backstab damage, lifesteal, +AP/+MP. **Reset any time for Gold** (100 + 25 per point).
- **Full Auto** (AI plays your Lanterns, stays on between fights) and **1×/2×/3× speed** for grinding.
- **Battle report after every fight:** damage, damage per round, healing, shields, damage taken,
  kills, best hit per unit (enemies optional); tap a unit for a per-skill breakdown (casts, hits,
  damage, average/best hit, crits, kills, healing, shields, statuses). Burn damage is credited to
  whoever applied it.

## 5e. Gear, difficulty, wipes, duplicates (decided)

- **Gear** (`data/gear.json`): 3 slots per Lantern: weapon, armor, charm. Some pieces are
  class-only. Same effect keys as talents.
  - **Common:** sold at the Market (Gear tab), 120–800 Gold.
  - **Rare:** ~3–4% chance per won labyrinth fight (random from the floor's pool), and story first clears.
  - **Epic:** FOE drops (20–25% each per kill) and the Ghal boss (first clear and a 15% drop).
  - Gear found on a dive sits in the bag and is **lost on a wipe**. Spare gear sells for 25% of its value.
- **Harder, slower** (tuned with `tools/sim_lab.gd`):
  - Monsters get +30% HP and +30% damage.
  - Everyone gets +8% stats and +3% damage per level.
  - Encounters are 3 monsters on B1 and 3–4 on B2. FOEs bring escorts.
  - XP to level = 100 + 40·L + 4·L².
  - Rewards cut: fewer Glints and Gold per fight, replays 15–25 Glints, daily win 100.
  - Targets for a 4-hero team: B1 at level 1 costs ~20% team HP per fight (≈3 fights per trip).
    The B1 FOE needs ~level 7–8 plus gear, and the B2 FOE ~level 10–12.
  - Recommended story levels: 1 / 5 / 9.
- **Inn costs Gold** (4 per level per hurt Lantern, +6 per level if fallen). It's free if you can't pay, so you can never get stuck.
- **Party wipe:** carried back to town, the bag is lost (materials and gear), and the rescuers take 10% of your Gold.
- **Duplicates:** each copy is +1 echo (max 5): +4% stats **and +1 talent point**. After echo 5,
  copies become Shards; 300 Shards buy a standard 5★ of your choice.
- **Story Isles:** hand-made fights with story, 3-star goals and one-time first-clear rewards
  (Glints and gear). They're the boss fights; the labyrinth is the grind.

## 6. First playable slice (what gets built first)

1. **Main menu:** Campaign, Kindle (summon), Roster, Team.
2. **3 campaign stages** with height and cover:
   *Ferry Ruins* (tutorial, mostly flat), *Cliffside Steps* (height matters),
   *Ghal's Spire* (boss).
3. **Battle screen:** 3D height-map arena, sprite units, tap a unit/tile to move, skill bar,
   AP/MP display, turn order bar, range/area highlight, damage preview, 4-way camera rotation,
   zoom, end turn. Works with touch and mouse.
4. **Enemy AI:** greedy — picks the best reachable skill/target by expected damage, uses height
   and flanking, healers heal when allies are low.
5. **Kindle screen:** standard + featured banner, 1×/10× kindles, odds table, pity counters,
   history.
6. **Roster/Team:** list owned Lanterns with level and Echo rank, pick up to 4 for battle.
7. **Placeholder art:** generated pixel sprites (one per character/enemy, color-coded by element)
   and simple colored tile blocks.
8. **Automated tests + headless fight simulations** (balance numbers per stage).
9. **Web build** playable on a phone, hostable as static files on the Windows VPS.

**Not in the slice:** story cutscenes, audio, skill tiers, multiplayer/PvP, cloud saves.

## 7. Decisions so far

| Topic | Decision |
|-------|----------|
| Name | **Driftlight** |
| Look | FFT-style 2.5D (3D height terrain, 2D pixel sprites, rotating isometric camera) |
| Mood | Dusk / relaxed evening |
| Multiplayer | Single player first, co-op dungeons/raids later, no PvP |
| Party size | Up to 4 Lanterns in single player; up to 8 in co-op dungeons/raids (bigger maps), split between players |
| Structure | Etrian Odyssey-style: menu town + first-person grid labyrinth with auto-map, FOEs, random encounters; fights are the 2.5D tactics battles. Grinding is intended |
| Currencies | Glints for summons; Gold (fights, selling) for shop and talent resets |
| Customization | Talent trees per class (reset for Gold; +1 point per echo) and gear (Market commons, rare monster drops, epic FOE/boss drops) |
| Difficulty | Harder and grindier (see 5e); Inn costs Gold; a wipe loses the bag and 10% Gold |
| Pulls | Kept: 1% base 5★, pity 70 (avg 1 in 41). ~3–5 pulls per day of normal play (100 Glints per pull: daily first win 100, first clears 300–500, replays 15–25, 1 per labyrinth fight), 20 free at start |
