# Rojek AutoPilot v0.4

Single-file executor script with a wide in-game panel for the Rojek client captured in this folder.

## What changed in v0.4

- **Anti-AFK toggle** (default ON): handles `Player.Idled` and sends a `VirtualUser` nudge so Roblox's ~20-minute idle kick never fires. It runs independently of Master/Dry Run; the diagnostics box shows the nudge count (`afk N`).

## What changed in v0.3

- **Fly / Teleport driver for mobile**: the game's bike is anchored and only unanchors on real input, so keyboard simulation does nothing on a phone. Fly dismounts and moves the **character** along the server waypoints via `CFrame`; Teleport snaps it waypoint-to-waypoint in capped hops. The local character is client-owned, so both actually move. The bike stays behind.
- **Inspection helpers**: `_G.RojekAuto.InspectControllers()` dumps the client controller module keys (`VehicleInputController`, `AutoDriveController`, …), and `_G.RojekAuto.DumpPhone()` lists visible phone buttons. Useful for finding a native mobile drive API or the Online button.

## What changed in v0.2

- **Wide horizontal panel** (800×450, auto-scaled): status + log on the left, all controls on the right. No more tall scrolling column.
- **Copy logs** button, plus `online` and `clear` in the log header. Falls back to a selectable popup if the executor has no clipboard API.
- **Merchant pickup flow**: on Rofood/Rosend/Romart the first leg is the shop. The script stops, invokes `DismountMotor`, walks to the cashier (PathfindingService + `ShopStaff`/customer model lookup), auto-answers the handover dialogue (`take`), then remounts and follows the customer leg.
- **Auto driver selection**: `Keyboard → Seat → Velocity → CFrame → Teleport → Fly` (Keyboard first on PC, character warps last on mobile), locked onto whichever actually moves. The probe log explains why.
- **Verified Auto Online**: retries against `StateSync.Availability`, backs off, gives up after 6 attempts, and the `online` log button forces a fresh try. After two failed attempts it opens the phone as a fallback.
- **Drive diagnostics** box (seat, mode, anchored, owner, wp, speed, shop phase) and a `Debug Drive` toggle.

## Flow

1. **Mount** — `SpawnMotor`, then sit in a seat that is either owner-tagged, newly spawned by our call, or the nearest empty unowned seat.
2. **Accept** — `OfferPending` → `AcceptOffer {OrderId}` after a short mount head start.
3. **Drive** — follows `RouteUpdate` / `StateSync.ActiveRoute` waypoints; latest route wins, including mid-leg reroutes.
4. **Rojek** — pickup dialogue (`board`) → dropoff → hold for `RewardFx`.
5. **Rofood / Romart** — merchant leg → dismount → walk to cashier → `take` dialogue → remount → **new route** to the customer → dropoff → reward.
6. **Rosend** — stop at the sender address and wait for the handover prompt/dialogue; there is no cashier to walk to.
7. Rombongan / `SecondLocationId` orders add another dropoff leg; it is handled by simply following the next server route.

## GUI

Left side:

- **Status card** — state, job/service/availability/seat/speed, target/leg/remaining waypoints, last reward, current drive reason.
- **Log** — color-coded, copyable. Header buttons: `online`, `copy`, `clear`.

Right side:

- Toggles: Master, Dry Run, Auto Online, Auto Accept, Auto Mount, Auto Dialogue, Auto Drive, Auto Shop, Debug Drive, Golden Only, Exchange Auto, Auto Deposit, Anti AFK.
- Driver mode cycler: `Auto`, `Keyboard`, `Velocity`, `Seat`, `CFrame`, `Teleport`, `Fly`, `Humanoid`, `None`. Default is `Teleport`.
- Golden Only (default OFF): accepts only `CurrentOrder.IsGolden = true`; non-golden offers are declined so they don't block the next one.
- Cruise speed, reply delay, accept delay steppers.
- Diagnostics box (live): seat, active mode, anchored, network owner, waypoint progress, shop phase, drive reason.

RightShift hides/shows the panel. X destroys the script and disconnects it.

## Why the bike may have been standing still

The real-game probe from testing showed `root=Chassis anchored=true owner=unknown`: the bike is anchored by the game until it receives actual drive input, so Seat, Velocity and even local CFrame writes all get reverted. On mobile there is no keyboard to fake, so v0.3 handles it in layers:

- **Auto** tries seat throttle/steer, direct velocity, per-frame bike CFrame, waypoint teleport and finally **Fly** (character movement). It logs each switch and locks the first mode that actually moves.
- **Fly** dismounts the character and moves it along the route at up to 45 studs/s via `CFrame`, roughly ground level. This works on mobile because the local character is client-owned; the anchored bike is irrelevant to it. **The bike stays behind.**
- **Teleport** also works on foot, but instead of a continuous glide it snaps to the server waypoints in hops of up to 60 studs every 0.35 s. It follows the road polyline, so it does not steer the bike into buildings or stall against one. **The bike stays behind.**
- The **Drive probe** line logs the seat name, assembly root, `Anchored`, network owner, and mode.
- `Drive[...]` debug lines (every 2 s) show waypoint, distance, velocity, seat and anchored state.
- If you still see `seat=no`, the problem is mounting, not driving. The log warns when no owned/new `VehicleSeat` appears after two `SpawnMotor` attempts.
- If Fly itself doesn't move, the game is rejecting client character CFrame too; the log will keep `d=` constant.

Use `copy` and send the `Drive probe` / `Drive[...]` / `Auto drive` lines if it still does not move.

## Merchant pickup (Rofood / Rosend / Romart)

- Detected by `ServiceType` + `TwoLeg`, and by the current route target matching `order.PickupLocationId`.
- On arrival: stop → `DismountMotor` → local unseat fallback → mount is suppressed.
- NPC lookup order: `workspace.RojekRuntime.ShopStaff` matching the route location id, then any cashier/staff, then `workspace.RojekRuntime.Customers` matching the order id.
- Pathfinding walks to the NPC; if a `ProximityPrompt` exists on the NPC it is held briefly.
- The dialogue handler prefers `take`/`ambil` while in the shop.
- After replying (or receiving the next non-merchant route), mount is re-enabled, the bike is reacquired (`Seat:Sit` or `SpawnMotor`), and the customer leg begins.

If the shop NPC cannot be found, the log warns after 12 s; the script still answers a dialogue if the server sends one.

## Anti-AFK

The client still gets kicked after ~20 minutes without real input, even if the autopilot is moving. **Anti AFK** (default ON) listens to `LocalPlayer.Idled` and sends:

```lua
game:GetService("VirtualUser"):CaptureController()
game:GetService("VirtualUser"):ClickButton2(Vector2.new(0, 0))
```

That counts as input and resets the idle timer before the kick. It is independent of Master/Dry Run; the diagnostics box keeps an `afk N` counter. If the log says `Anti-AFK: VirtualUser nudge failed`, the executor blocks that service — tell me which executor and we'll use its input API instead.

## Dry Run

Dry Run blocks **all** server action remotes: `SpawnMotor`, `AcceptOffer`, `SetOnline`, `DismountMotor`, and `Dialogue:Choose`. The log still prints them as `[dry] ...`, so the state machine looks like it is working while nothing is sent. Use it to watch routes and driving; turn it off when you want the script itself to accept/spawn/go online. After toggling Dry Run off, a still-pending offer is accepted automatically.

## Auto Online

- `StateSync.Availability` is tracked; every change is logged.
- If it is not `Online` while the automation is running (and not Dry Run), `SetOnline(true)` is retried with backoff (6 attempts).
- **Each attempt now runs the phone sequence first**: `PlayerAction:ToggleService { ServiceType = "Rojek", Enabled = false }`, then `RecordTutorialStep { EventKey = "OpenPhone" }`, then `{ EventKey = "OpenDriverApp" }`, then `SetOnline(true)`. The current build ignores `SetOnline` unless those tutorial steps are recorded.
- The `online` button in the log header forces a retry. After two failed attempts the script opens the phone through the game's `ClientBridge` so you can press Online.
- The whole sequence runs in its own thread so it never stalls driving.

## Inspection helpers (use these if Fly breaks the job flow)

The clean mobile solution would be to call the game's own driving routine instead of flying. Run these once in the executor console while the game is running and send the output:

```lua
_G.RojekAuto.InspectControllers()
```

It logs the keys/types of `VehicleInputController`, `AutoDriveController`, `NavigationController`, and `AppController`. If `VehicleInputController` exposes a throttle/steer/input setter, we can wire it and keep the bike/game flow intact.

For the Online button:

```lua
_G.RojekAuto.DumpPhone()
```

Open the phone dashboard first; it logs every visible `GuiButton` with its full name, text, position, and size.

## Recommended test

1. Run with **Dry Run ON**, Master ON, watch the probe/diagnostics.
2. Take an offer manually. Confirm the log reads `Route -> ...`; on mobile Auto should reach `Auto drive: trying Teleport` / `Fly` and lock it (or switch the mode cycler to **Teleport** directly to skip the trials).
3. If it moves, you can leave Dry Run OFF for a real run. `SetOnline`, `AcceptOffer`, `Dialogue:Choose`, `SpawnMotor`, `DismountMotor` then fire for real.
4. For the first live delivery, keep Debug Drive ON and watch the merchant dismount/walk/remount sequence. With Fly the bike stays behind, so remount is intentionally skipped.

## Tuning

| Symptom | Fix |
|---|---|
| Mount fail | Check log for seat detection; add the real owner attribute to `OWNER_ATTRS` |
| Bike moves oddly on CFrame | Use `Velocity`/`Seat`, or keep `Auto` and inspect which mode locked |
| Smashing into buildings / stopping mid-route | Switch Driver mode to `Teleport` (or `Fly`) |
| Fly/Teleport arrives but customer won't board | Keep **Auto Mount** ON; on arrival the script clears the old seat and calls `SpawnMotor` to put a bike at the pickup |
| Stops short of trigger | Lower `CFG.arriveRadius` (default 8) |
| Cashier not found | Check the NPC's actual parent/name; adjust `findShopNpc` |
| No online | Press `online`; inspect the `SetOnline ->` response in the log |
| Steering reversed in Seat mode | `CFG.steerInvert = true` |

## Caveats

- No route is computed locally; the script only follows server waypoints.
- `Fly`/`Teleport` move your character, not the bike. On arrival the script clears the stale seat and calls `SpawnMotor` again, so a bike is recalled/spawned at the destination before a Rojek pickup boards. If the server refuses to move the old bike, that pickup can still break. Deliveries (Rofood/Rosend/Romart) are the best fit because the merchant leg already happens on foot.
- `Fly`/`Teleport`/`CFrame` bypass collisions and are the riskiest movement layers. Keep the speed reasonable (45 cap for Fly; 60-stud hops for Teleport) and test one order at a time.
- `CFrame`/velocity overrides, flying, and forced seating may violate the game's rules or server validation.
- The dismount/remount shop flow is inferred from your description plus the captured cashier dialogue; the NPC names/ranges may need small adjustments.

## Hosting / loading remotely (fixes the executor paste/size limit)

The readable source is ~211 KB, which can exceed some executor fetch/compile limits. The loader tries the generated **`rauto.min.lua`** (~117 KB) first, then `rauto.lua`, across four hosts. It also wraps compilation in `pcall` so an oversized source falls through to the minified build instead of aborting. Paste only `RojekAutoLoader.lua` into the executor.

### Option A — public GitHub repo (this is the current setup)

1. Repo: `https://github.com/fajarizz/rauto` (branch `main`).
2. Files: `rauto.lua` (source, for editing) and `rauto.min.lua` (generated, what the fallback uses).
3. `RojekAutoLoader.lua` resolves the latest commit SHA, then tries these in order:
   ```text
   https://raw.githack.com/fajarizz/rauto/<sha>/rauto.min.lua
   https://cdn.jsdelivr.net/gh/fajarizz/rauto@<sha>/rauto.min.lua
   https://raw.githubusercontent.com/fajarizz/rauto/<sha>/rauto.min.lua
   https://cdn.statically.io/gh/fajarizz/rauto/<sha>/rauto.min.lua
   ...then the same four for rauto.lua
   ```
4. Paste **only the loader** into the executor. It prints `[rauto] ...` warnings if every source fails. The `?v=os.time()` query keeps it on the newest commit.

If you edit `rauto.lua` yourself, the loader keeps using the source as long as the executor can compile it. Regenerate the fallback after big changes with:
```sh
npx luamin -f rauto.lua > rauto.min.lua
```
(or ask me and I'll rebuild it).

### Option B — secret Gist (unlisted, no repo needed)

1. gist.github.com → filename `rauto.lua` → **Create secret gist**.
2. Click **Raw**; the URL is `https://gist.githubusercontent.com/<user>/<gist-id>/raw/rauto.lua`.
3. Put that URL into the loader (or directly into `game:HttpGet`). Editing the gist keeps the same `/raw/` URL; the un-hashed form follows the latest revision.

Secret gists are unlisted, not private: anyone with the URL can read it.

### Option C — executor workspace file

If your executor exposes `readfile` (Wave/Delta/Swift workspaces, etc.):

1. Put `rauto.lua` in the executor's workspace/auto-exec folder.
2. Run:
   ```lua
   loadstring(readfile("rauto.lua"), "RojekAuto")()
   ```
This avoids HTTP entirely but is executor-specific.

### If GitHub raw is blocked

`raw.githubusercontent.com` can be blocked or hang on some mobile ISPs. Use the githack
mirror, which serves the current `main` contents immediately:

```lua
loadstring(game:HttpGet("https://raw.githack.com/<user>/<repo>/main/rauto.lua?v=" .. os.time()))()
```

jsDelivr also works but caches `@main` for up to 12 hours, so a fresh push can look stale
there until the cache expires or is purged.

### Private repos

A plain raw URL does **not** work for private repos. You would have to send a GitHub token from the loader, which anyone who sees the loader can read — do not do that. Use a public repo, a secret gist, or a random-path static host instead.

### What not to publish

Upload only `rauto.lua`, `RojekAutoLoader.lua`, and this README. The other `.lua` files in this folder are Cobalt captures containing session data and other players' names/ids; do not push them to a public repo.

### Loader (minimal version)

```lua
local url = "https://raw.githack.com/<user>/<repo>/main/rauto.lua?v=" .. os.time()
local ok, code = pcall(game.HttpGet, game, url)
if not ok then warn("fetch failed: " .. tostring(code)) return end
local fn, err = loadstring(code, "RojekAuto")
if not fn then warn("compile failed: " .. tostring(err)) return end
local ok2, err2 = pcall(fn)
if not ok2 then warn("runtime error: " .. tostring(err2)) end
```

If the executor has no `setclipboard`, the log's `copy` button falls back to a selectable popup; that does not affect remote loading.
