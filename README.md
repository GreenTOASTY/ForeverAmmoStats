# ForeverAmmoStats

ForeverAmmoStats estimates how much longer a hunter's selected ammunition will last in World of Warcraft: Forever. Its movable English or German display shows carried ammo, estimated usage per hour, and time remaining. Options include font size, opacity, a stock bar relative to the most recent refill, and a visual warning below 15 minutes. The addon uses no external libraries.

## Installation

Copy this repository's inner `ForeverAmmoStats` folder into `World of Warcraft/_forever_/Interface/AddOns/`. For a packaged ZIP, extract it into the same `AddOns` directory. The resulting path should end in `AddOns/ForeverAmmoStats/ForeverAmmoStats.toc`.

Restart WoW after the first installation if it was already running. A reload is usually sufficient for updates to Lua files the client already knows about. The addon targets Forever Interface 16001.

## Commands

| Command | Action |
|---|---|
| `/fas` | Open the addon's settings |
| `/fas lock` | Toggle the window lock. Drag with the left mouse button while unlocked. |
| `/fas reset` | Start a new measurement and stock baseline |
| `/fas show` | Always show the window |
| `/fas hide` | Hide the window |
| `/fas auto` | Restore automatic visibility for hunters with a bow, crossbow, or gun equipped |

The client saves display settings per character. Measurement history is held in memory and starts fresh after a reload or login.

## How the estimate works

Forever's ammo slot identifies the selected item. Its inventory count covers the carried stacks of that item, including stacks in a quiver or ammo pouch. The addon samples on inventory and equipment events and combines notifications for the same change. The display refreshes up to once a second with the samples already in memory.

The rolling window covers up to 15 minutes of elapsed online time, including combat breaks, travel, and looting. The addon aggregates losses in one-second buckets and computes:

```text
used per hour = counted losses × 3600 / elapsed seconds
seconds left  = remaining stock × 3600 / used per hour
```

An estimate needs at least 60 seconds and three counted units. With zero recent use after warm-up, the hourly rate is zero and the ETA is blank. An empty stock shows zero time left immediately. Estimates above 24 hours display as `>24h`. Refills increase the stock baseline without reducing the measured usage. Selecting a different ammo item or going from an arrow weapon to a gun starts a fresh measurement.

## Known limitations

- Inventory events describe net changes. A decrease is treated as usage during combat and for two seconds afterward, with losses ignored while an item is on the cursor or during recognized merchant, mail, bank, auction, and trade interactions. A shot outside that combat window can be missed. Losses and pickups in one update can cancel each other out, and an unexplained in-combat loss can be mistaken for a shot.
- The addon tracks the item in the ammo slot. Other ammo in bags and ammo in banks or mail are excluded. When the slot clears, the addon can still report zero for the last selected item if its carried count is zero. A fresh login with no selected item shows “No ammo selected.”
- The display is an independent frame with its own position and settings. It does not modify EllesmereUI or Naowh Forever frames, saved data, or functions. Their coexistence and actual client timing still need an in-game check.

## Verification

Run `lua tests/run.lua` from the repository root with Lua 5.1. The tests cover the rate and ETA, pauses and idle expiry, restocking, net-zero bag transfers, item swaps, empty ammo, reload and relog simulation, character isolation, restricted or missing API data, and the settings and slash commands. The tests use mock client events. The API review is based on the [Forever API index](https://wowaddons.gg/forever-api.md) and the [Forever FrameXML mirror](https://github.com/Gethe/wow-ui-source/tree/733304ddcbc8d5253be566457fd2e95f59985d76).

Pending in-game verification covers counts split across carried bags, event ordering around the last shot, moving and splitting stacks, reload and character settings persistence, and running alongside EllesmereUI and Naowh Forever. See [the policy review](POLICY.md) for the distribution and runtime checks.

Licensed under the [MIT License](LICENSE).
