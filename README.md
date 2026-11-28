# +1 Huss Every Step 🏃💨

A Roblox running game: every step you take gives you **+1 Huss**, and Huss is speed. The faster you go, the faster and louder you go *"huss huss huss."* Sprint down the track, dodge obstacles, outrun the thing chasing you, collect Wins at gates, unlock new worlds, rebirth, and do it all again faster.

Built with [Rojo](https://github.com/rojo-rbx/rojo) 7.7.1 (managed by Rokit). All code is Luau. Full design in [`SPEC.md`](SPEC.md).

## How it plays

- **+1 Huss per step.** The server checks that you're really moving, counts every 4 studs as a step, and rate-limits gains. Huss maps to WalkSpeed on a log curve (Huss 100 ≈ 112, 10K ≈ 292, 1M ≈ 476, hard cap 500), so the number keeps growing while the speed levels off.
- **The huss.** The breathing sound speeds up and gets louder with speed. The FOV widens from 70 to 110, speed lines and camera shake kick in, "+1" pops over your head, and milestone banners appear ("HUSS 1K!!", "LUNGS ON FIRE", "HUSSING TOO HARD", ... "HUSS GOD").
- **Gates and Wins.** Each world is a long straight track with 4 Win gates. Each gate pays out once per lap. Clearing the last gate finishes the lap and sends you to the next world if you've unlocked it.
- **Obstacles.** Hurdles (jump them), walls with a gap, sliding movers, jump pads, speed boosts, and lines of Huss orbs. Hitting an obstacle trips you (ragdoll, lose 2% Huss). Every clean pass builds a **combo** (up to x20) that boosts orb Huss and gate Wins.
- **Chasers.** A low-poly creature spawns behind you and runs a bit slower than the speed expected for that section. If it catches you, you ragdoll, lose 15% of this run's Huss, and respawn at the last gate you cleared (or the start). You can buy a Revive to keep your Huss. The first 150 studs are a safe zone.
- **Rebirth.** Costs 50K Huss (more each time). It resets your Huss and world progress, gives a permanent +0.5x Huss multiplier, and you keep your Wins, upgrades and trails.

### Worlds

| # | World | Unlocks at | Length | Twist |
| --- | --- | --- | --- | --- |
| 1 | Huss Valley | start | 4,000 studs | dirt road, low-poly hills |
| 2 | The Party Street | 2K Huss | 8,000 studs | every house is partying except you; flashing windows |
| 3 | The Moon | 25K Huss | 12,000 studs | 0.3x gravity, so jump pads send you flying |

### Shop

- **Wins upgrades:** *Bigger Lungs* (+0.25x Huss per level) and *Huss Capacity* (+2 max steps/sec per level).
- **Trails (Wins):** Dust, Bubblegum, Fire, Rainbow, Galaxy, plus Golden for VIP.
- **Game passes:** 2x Huss, Auto Huss (gain while standing still), VIP (chat tag, golden trail, +10% Wins).
- **Developer products:** +1,000 Huss, Skip to next world, Revive.

Leaderstats: `Huss`, `Wins`, `Rebirths`.

## Run it

```bash
rokit install                   # installs rojo 7.7.1 from rokit.toml
rojo build -o huss-game.rbxlx   # first time: build a place file and open it in Studio
rojo serve                      # then connect from the Rojo plugin in Studio
```

Everything (tracks, gates, obstacles, houses, chasers) is generated from code, so nothing has to be placed by hand. Place files (`*.rbxl` / `*.rbxlx`) are git-ignored.

## One-time setup in Studio

1. **Saving:** publish the place, then go to Game Settings → Security and turn on *Enable Studio Access to API Services*. If it's off, the game still runs; it just warns that progress won't save.
2. **Huss sound:** upload `assets/huss.wav` and `assets/huss_triple.wav` (View → Asset Manager → Bulk Import, or Creator Dashboard → Audio). Paste the ids into `src/shared/Config.luau` → `Config.Sound.HussId` / `HussTripleId` as `"rbxassetid://<id>"`. Until then, a built-in Roblox swoosh plays as a placeholder. You can also set `PartyMusicId` for The Party Street.
3. **Monetization:** create the 3 game passes and 3 developer products in the Creator Dashboard and paste their ids into `Config.GamePasses` / `Config.Products`. While an id is `0`, its button fakes the purchase in Studio so you can test it.
4. **Testing shortcut:** set `Config.Debug.StudioStartingHuss` to start with Huss in Studio (ignored in live servers).

## Design rules

- **Server authoritative.** Only the server grants Huss, Wins and purchases. Clients only send requests that the server validates (spend Wins, rebirth, teleport to an unlocked world), and every remote is cooldown-guarded.
- **Obstacle hits are decided on the server** by checking where you crossed each obstacle's line, so it works at any speed. Obstacle parts are visual only.
- **Saving** uses DataStore with session locking, autosave every 60s, save on leave and on `BindToClose`, and retry with backoff.
- **Every tunable number** (gain rate, speed curve, worlds, gates, obstacles, prices) lives in `src/shared/Config.luau`.

## Layout

Rojo maps `src/shared` → `ReplicatedStorage.Shared`, `src/server` → `ServerScriptService.Server`, and `src/client` → `StarterPlayerScripts.Client`.

| File | What it does |
| --- | --- |
| **shared** | |
| `Config.luau` | every tunable number |
| `Tracks.luau` | track geometry math (shared by server and client) |
| `Remotes.luau` | RemoteEvent definitions |
| `Format.luau` | big-number formatting (1.2K, 3.4M, 5.6B) |
| **server** | |
| `PlayerData.luau` | saved profile + per-run state, leaderstats, multipliers |
| `DataService.server.luau` | DataStore load/save, session lock, autosave |
| `HussService.server.luau` | +1 Huss on movement, rate limit, Huss → WalkSpeed |
| `WorldService.server.luau` | builds worlds; spawning, gates, laps, unlocks, teleports, rebirth |
| `WorldBuilder.luau` | procedural Huss Valley / Party Street / Moon |
| `World.luau` | shared world actions (teleport, notify) |
| `ObstacleService.server.luau` | obstacles, pads, orbs, trips, combos |
| `ChaserService.server.luau` | chasers, catch, respawn |
| `Ragdoll.luau` | server-side ragdoll (Motor6D ↔ ball sockets) |
| `PurchaseService.server.luau` | game passes, ProcessReceipt, Wins shop, trails |
| `Guard.luau` | per-player cooldowns on client → server remotes |
| **client** | |
| `ClientState.luau` | client mirror of the profile, toasts, purchase prompts |
| `HussFX.client.luau` | huss sound cadence, FOV, speed lines, shake, +1 popups |
| `ObstacleFX.client.luau` | mover animation, orb pickup, jump pads, trip/combo/boost feedback |
| `WorldFX.client.luau` | per-world lighting, moon gravity, party lights, ragdoll |
| `UI.client.luau` | HUD, shop, rebirth, worlds, revive/skip, milestones, VIP tag |

## Git workflow

Commit after each build step passes playtest (see `CLAUDE.md`). Use branches for risky features and tag releases when you publish (`git tag v1.0`). Studio-built content isn't in Git, so back it up through Creator Hub version history and *File → Save to File As*.
