# +1 Huss Every Step 🏃💨

Roblox game built with [Rojo](https://github.com/rojo-rbx/rojo) 7.7.1. See `SPEC.md` for the design.

## Run it

```bash
rojo build -o huss-game.rbxlx   # first time
rojo serve                      # then connect from the Rojo plugin in Studio
```

Everything (tracks, gates, houses, chasers) is generated from code, so there's nothing to place by hand.

## One-time setup in Studio

1. **Saving:** Game Settings → Security → turn on *Enable Studio Access to API Services* (the place must be published first). If it's off, the game still runs; it just warns that progress won't save.
2. **Huss sound:** upload `assets/huss.wav` and `assets/huss_triple.wav` (View → Asset Manager → Bulk Import, or Creator Dashboard → Audio). Paste the ids into `src/shared/Config.luau` → `Config.Sound.HussId` / `HussTripleId` as `"rbxassetid://<id>"`. Until then, a built-in Roblox swoosh plays as a placeholder.
3. **Monetization:** create the 3 game passes and 3 developer products in the Creator Dashboard. Paste their ids into `Config.GamePasses` / `Config.Products`. While an id is `0`, its button fakes the purchase in Studio so you can test it.

## Layout

| File | What it does |
| --- | --- |
| `src/shared/Config.luau` | every tunable number |
| `src/shared/Tracks.luau` | track geometry math (shared) |
| `src/server/PlayerData.luau` | profile + run state, leaderstats, multipliers |
| `src/server/DataService.server.luau` | DataStore load/save, session lock, autosave |
| `src/server/HussService.server.luau` | server-side +1 Huss on movement, speed curve |
| `src/server/WorldService.server.luau` | builds worlds; gates, laps, unlocks, rebirth |
| `src/server/WorldBuilder.luau` | procedural Huss Valley / Party Street / Moon |
| `src/server/ChaserService.server.luau` | chasers, catch, ragdoll |
| `src/server/PurchaseService.server.luau` | passes, ProcessReceipt, Wins shop, trails |
| `src/client/HussFX.client.luau` | huss sound cadence, FOV, speed lines, +1 popups |
| `src/client/WorldFX.client.luau` | per-world lighting, moon gravity, party lights, ragdoll |
| `src/client/UI.client.luau` | HUD, shop, rebirth, worlds, revive/skip, milestones |
