# +1 Huss Obby 🏃💨

A Roblox obby where Huss is speed: grab spinning gold **Huss coins** to get faster, and the faster you go, the faster and louder you go *"huss huss huss."* Hop across stages over lava, punch and the void of space, collect Wins at gates, unlock new worlds, rebirth, and do it all again faster.

Built with [Rojo](https://github.com/rojo-rbx/rojo) 7.7.1 (managed by Rokit). All code is Luau. Full design in [`SPEC.md`](SPEC.md).

## How it plays

- **Huss per coin.** Coins line the course in rows, zigzags, snakes and jump arcs. Each one is worth more the further along the world you are; mega coins (10x) sit in risky spots. The server checks every pickup. Huss maps to WalkSpeed on a log curve (Huss 100 ≈ 112, 10K ≈ 292, 1M ≈ 476, hard cap 500), so the number keeps growing while the speed levels off.
- **The obby.** Each world's lane is a pit. The course is numbered **stages** over it with a **checkpoint** after each. Fall in and you're back at your checkpoint, minus 1% Huss. Stages: platform hops, tightropes, moving and bobbing platforms, falling glass tiles, kill tiles (don't step on red), sweeper discs, sideways conveyors, truss walls, pick-a-door (some floors are fake), and launch-pad gaps. Gaps are sized to stay jumpable at the section's "safe" speed, and platforms stretch the faster you're expected to go.
- **Runway hazards** between stages: hurdles, hurdle runs, walls, sliding walls, movers, wrecking balls, blinking lasers, limbo bars and banana peels. Lasers, sweepers and kill tiles send you back to your checkpoint; the rest knock you down (ragdoll, lose 2% Huss). Clean stages build a **combo** (up to x20) that boosts coin Huss and gate Wins.
- **The huss.** The breathing sound speeds up and gets louder with speed. The FOV widens from 70 to 110, speed lines and camera shake kick in, "+N" pops over your head, and milestone banners appear ("HUSS 1K!!", "LUNGS ON FIRE", "HUSSING TOO HARD", ... "HUSS GOD").
- **Gates and Wins.** Each world has 4 Win gates (they're checkpoints too). Each gate pays out once per lap. Clearing the last gate finishes the lap and sends you to the next world if you've unlocked it.
- **Starts easy, gets harder.** Built for ~10 year olds. The first stages are wide, slow and forgiving; new stage types unlock as you go and everything gets narrower, faster and trickier toward the end of the Moon (`Config.Difficulty`). You can't leave the course: walls and a ceiling keep you in, and stepping outside the lane sends you back to your checkpoint. Lost Huss to a fall? A Revive gives it back.
- **Rebirth.** Costs 50K Huss (more each time). It resets your Huss and world progress, gives a permanent +0.5x Huss multiplier, and you keep your Wins, upgrades and trails.

### Worlds

| # | World | Unlocks at | Length | Twist |
| --- | --- | --- | --- | --- |
| 1 | Huss Valley | start | 4,000 studs | lava pit, low-poly hills |
| 2 | The Party Street | 2K Huss | 8,000 studs | a pool of glowing punch; every house is partying except you |
| 3 | The Moon | 25K Huss | 12,000 studs | the void of space; 0.3x gravity, so jumps and launch pads go huge |

### Shop

- **Wins upgrades:** *Bigger Lungs* (+0.25x Huss per level) and *Coin Magnet* (+0.6 studs coin pickup reach per level).
- **Trails (Wins):** Dust, Bubblegum, Fire, Rainbow, Galaxy, plus Golden for VIP.
- **Game passes:** 2x Huss, Auto Huss (5 Huss/sec while standing still), VIP (chat tag, golden trail, +10% Wins).
- **Developer products:** +1,000 Huss, Skip to next world, Revive.

Leaderstats: `Huss`, `Wins`, `Rebirths`.

## Run it

```bash
rokit install                   # installs rojo 7.7.1 from rokit.toml
rojo build -o huss-game.rbxlx   # first time: build a place file and open it in Studio
rojo serve                      # then connect from the Rojo plugin in Studio
```

Everything (obby stages, gates, coins, houses) is generated from code, so nothing has to be placed by hand. Place files (`*.rbxl` / `*.rbxlx`) are git-ignored.

## One-time setup in Studio

1. **Saving:** publish the place, then go to Game Settings → Security and turn on *Enable Studio Access to API Services*. If it's off, the game still runs; it just warns that progress won't save.
2. **Huss sound:** upload `assets/huss.wav` and `assets/huss_triple.wav` (View → Asset Manager → Bulk Import, or Creator Dashboard → Audio). Paste the ids into `src/shared/Config.luau` → `Config.Sound.HussId` / `HussTripleId` as `"rbxassetid://<id>"`. You can also set `PartyMusicId` for The Party Street.
3. **Monetization:** create the 3 game passes and 3 developer products in the Creator Dashboard and paste their ids into `Config.GamePasses` / `Config.Products`. While an id is `0`, its button fakes the purchase in Studio so you can test it.
4. **Testing shortcut:** set `Config.Debug.StudioStartingHuss` to start with Huss in Studio (ignored in live servers).

## Design rules

- **Server authoritative.** Only the server grants Huss, Wins and purchases. Clients only send requests that the server validates (spend Wins, rebirth, teleport to an unlocked world), and every remote is cooldown-guarded.
- **Coin pickups and hazard hits are decided on the server** by checking where you crossed each one's line, so it works at any speed. Moving hazards use shared formulas (`Hazards.luau`) so the client animation matches what the server checks. Platforms are real collidable parts; moving ones are animated on the client and carry you.
- **Saving** uses DataStore with session locking, autosave every 60s, save on leave and on `BindToClose`, and retry with backoff.
- **Every tunable number** (coin values, speed curve, worlds, gates, obby sizing, obstacle mix, prices) lives in `src/shared/Config.luau`.

## Layout

Rojo maps `src/shared` → `ReplicatedStorage.Shared`, `src/server` → `ServerScriptService.Server`, and `src/client` → `StarterPlayerScripts.Client`.

| File | What it does |
| --- | --- |
| **shared** | |
| `Config.luau` | every tunable number |
| `Tracks.luau` | track geometry math (shared by server and client) |
| `Hazards.luau` | timing formulas for moving hazards and platforms (server checks + client animation) |
| `Remotes.luau` | RemoteEvent definitions |
| `Format.luau` | big-number formatting (1.2K, 3.4M, 5.6B) |
| **server** | |
| `PlayerData.luau` | saved profile + per-run state, leaderstats, multipliers |
| `DataService.server.luau` | DataStore load/save, session lock, autosave |
| `HussService.server.luau` | Huss → WalkSpeed, Auto Huss pass |
| `WorldService.server.luau` | builds worlds; spawning, falls, gates, laps, unlocks, teleports, rebirth |
| `WorldBuilder.luau` | procedural Huss Valley / Party Street / Moon (cliffs, pit, scenery) |
| `World.luau` | shared world actions (teleport, notify) |
| `ObstacleService.server.luau` | obby stages, checkpoints, coins, hazards; server-side hits and pickups |
| `Ragdoll.luau` | server-side ragdoll (Motor6D ↔ ball sockets) |
| `PurchaseService.server.luau` | game passes, ProcessReceipt, Wins shop, trails |
| `Guard.luau` | per-player cooldowns on client → server remotes |
| **client** | |
| `ClientState.luau` | client mirror of the profile, toasts, purchase prompts |
| `HussFX.client.luau` | huss sound cadence, FOV, speed lines, shake, +N popups |
| `ObstacleFX.client.luau` | animates hazards and moving platforms, falling tiles, coin spin/pop, stage counter, trip/fall feedback |
| `WorldFX.client.luau` | per-world lighting, moon gravity, party lights, ragdoll |
| `UI.client.luau` | HUD, shop, rebirth, worlds, revive/skip, milestones, VIP tag |

## Git workflow

Commit after each build step passes playtest (see `CLAUDE.md`). Use branches for risky features and tag releases when you publish (`git tag v1.0`). Studio-built content isn't in Git, so back it up through Creator Hub version history and *File → Save to File As*.
