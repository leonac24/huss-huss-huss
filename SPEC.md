# +1 Huss Every Step 🏃💨 — Game Spec

Roblox game built with Rojo. All code is Luau. You (Claude Code) write every script; the human playtests in Studio and reports errors from the Output window.

## The pitch
Every Huss coin you grab gives you Huss (speed). The faster you go, the faster and louder you go "huss huss huss." Hop through the Huss Valley obby, reach new worlds, rebirth, go even faster. Dumb, loud, clippable.

Title for publishing: `[NEW] +1 Huss Every Step 🏃💨`

## Core loop
1. Player spawns at the start of an obby course (Huss Valley). The lane is a pit (lava / punch / the void of space); the course is numbered **stages** over it with a **checkpoint** after each. Fall in = back to your checkpoint, minus 1% Huss.
2. Spinning gold **Huss coins** line the course. Each coin gives Huss (value scales with the section; mega coins sit in risky spots and are worth 10x). Coins respawn every lap.
   - Obby stages: platform hops, tightropes, moving/bobbing platforms, falling glass tiles, kill tiles (don't step on red), sweeper discs, sideways conveyors, truss walls, pick-a-door (some floors are fake), launch-pad gaps.
   - Runway hazards between stages: hurdles, hurdle runs, walls, sliding walls, movers, wrecking balls, lasers, limbo bars, banana peels.
   - Lasers, sweepers and kill tiles send you back to your checkpoint; the rest just knock you down. Clean stages build a combo that boosts coin value and gate Wins.
   - Gaps are sized to stay jumpable at the section's "safe" speed; platforms get longer the faster you're expected to go.
3. Huss converts into actual WalkSpeed (with a soft cap, see below).
4. Distance markers along the road. Reaching **gates** at the end of each section awards **Wins**.
5. Wins buy upgrades (Huss multipliers, trails).
6. **Rebirth**: reset Huss and world progress → permanent Huss multiplier.
7. Repeat, faster.

## Huss feedback (this is the whole joke — make it great)
- One "huss" breathing sound effect (placeholder asset ID in `Config.luau`; human will record their own).
- Play it on a cadence tied to speed: slow at low Huss, frantic at high Huss.
- `Sound.PlaybackSpeed` and volume increase with Huss (clamped so it stays funny, not painful).
- Camera FOV widens with speed (70 → ~110).
- Wind/speed-line particles appear above a threshold.
- Floating "+1" text pops above the player's head on each gain (client-side, throttled).
- Milestone popups: "HUSS 100", "HUSS 1K", "HUSS 10K", "HUSSING TOO HARD" etc.

## Worlds (each unlocks at a Huss threshold)
1. **Huss Valley**: dirt road, low-poly hills, weird low-poly creatures chasing from behind.
2. **The Party Street**: suburban street, every house is having a party with music and lights. You are not invited. Signs say "everybody's partying except you."
3. **The Moon**: low gravity, huss echoes.
Each world is a longer track with Win gates spaced along it. Thresholds and rewards live in `Config.luau`.

## Difficulty (audience: ~10 year olds)
- Difficulty ramps from 0 (first stage of Huss Valley) to 1 (end of the Moon); each world is a third, rising along its length.
- The first 3 stages are always gentle (wide platform hops, coins, a hurdle). Stage types unlock one by one as difficulty rises (`Config.Difficulty.Unlock`); lasers and conveyors don't show up until The Party Street.
- Easy stages are wider, longer, slower and more forgiving: smaller gaps, wide tightropes, slow movers, fewer red tiles, tiles that wait longer before falling, one fake door at most.
- No chasers: the obby is the challenge.
- You can't leave the lane: tall invisible walls and a ceiling, and the server sends anyone outside the lane back to their checkpoint.

## Stats (leaderstats)
- `Huss` (current speed stat)
- `Wins`
- `Rebirths`

## Monetization (all server-validated)
Game passes:
- **2x Huss**: double Huss gain, permanently
- **Auto Huss**: gain Huss while standing still (AFK-friendly)
- **VIP**: chat tag, golden trail, +10% Wins

Developer products (repeatable):
- **+1,000 Huss** instant boost
- **Skip to next world**
- **Revive** (get back the Huss you just lost to a fall or knockdown)

Prompt purchases at natural moments: near a locked world gate, on milestone popups. Never block core play.

## Technical rules (must follow)
- **Server authoritative.** Huss is incremented ONLY on the server. The server checks every coin pickup (and every obstacle hit) from where the player crossed it. The client never sends "give me Huss."
- **Rate limit** gains per second on the server to prevent exploit spam.
- **Speed soft cap:** Roblox physics breaks at extreme WalkSpeed. Map Huss → WalkSpeed with a curve (e.g. logarithmic) and a hard cap (~500). The displayed Huss number can keep growing forever; actual speed growth slows. Tune in `Config.luau`.
- **Purchases:** use `MarketplaceService.ProcessReceipt` on the server. Only return `PurchaseGranted` after the reward is applied AND saved. Handle player leaving mid-purchase.
- **Saving:** DataStore (or ProfileStore-style session locking) for Huss, Wins, Rebirths, owned upgrades, unlocked worlds. Save on leave, on interval, and on `game:BindToClose`. Retry with backoff on failure.
- **Big numbers:** format as 1.2K / 3.4M / 5.6B in UI.
- All tunable numbers (thresholds, multipliers, prices, sound timing) go in `src/shared/Config.luau`.

## File layout (Rojo)
```
src/
  server/
    HussService.server.luau      -- movement check, +1 Huss ticks, speed curve
    DataService.server.luau      -- load/save, session handling
    PurchaseService.server.luau  -- game passes, ProcessReceipt
    WorldService.server.luau     -- gates, Wins, world unlocks, rebirth
  client/
    HussFX.client.luau           -- huss sound cadence, FOV, particles, +1 popups
    UI.client.luau               -- stats HUD, shop, rebirth button, milestone popups
  shared/
    Config.luau                  -- all tunable values
    Format.luau                  -- number formatting
    Remotes.luau                 -- RemoteEvent/Function definitions
```
Worlds/tracks can be generated procedurally from code (low-poly parts: road segments, hills, houses, gates) so nothing has to be hand-placed in Studio.

## Build order
1. Rojo project + leaderstats + server-side +1 Huss on movement + speed curve. **Playtest.**
2. Huss sound/FOV/particles/+1 popups. **Playtest. This must feel funny before moving on.**
3. Procedural Huss Valley track + Win gates + saving.
4. Obstacles + ragdoll on hits.
5. Rebirth + worlds 2–3.
6. Shop UI + game passes + dev products.
7. Polish: milestone popups, trails, thumbnails/icons (human handles).

## Out of scope for v1
Pets, trading, daily rewards, leaderboards beyond leaderstats. Add after launch if the game gets players.
