# WoW add-on policy review

The [Blizzard WoW User Interface Add-On Development Policy](https://eu.forums.blizzard.com/en/wow/t/wow-user-interface-add-on-development-policy/1642) was reviewed on December 9, 2026, before development and checked again before publication. This is the project's own review. It does not represent an approval or endorsement from Blizzard.

| Area | Implementation reviewed |
|---|---|
| Cost and source | The add-on is free under the MIT license. The repository and any addon ZIP contain readable, unobfuscated Lua source. |
| In-game content | The UI displays only ammunition estimates and local settings. It contains no advertising, donation requests, or objectionable material. |
| Gameplay and API restrictions | Inventory and equipment APIs query the player's own data. Nothing buys, equips, moves, or consumes an item, executes a protected action, or sends a game command. Restricted values are discarded or replaced by an available documented count. |
| Data and dependencies | The addon has no runtime process outside WoW, telemetry, network calls, or chat messages. The only persisted data is the character's local display settings. |
| Performance | Inventory reads occur in response to coalesced events. The refresh timer only updates the visible estimate. The rolling history has at most 900 one-second buckets and is kept in memory. |
| Terms and platform control | The addon uses documented APIs and ordinary non-secure widgets. Blizzard retains control of API availability and add-on functionality. |

The API review used Blizzard-authored [API documentation and FrameXML for Forever](https://github.com/Gethe/wow-ui-source/tree/733304ddcbc8d5253be566457fd2e95f59985d76), including the Camelot paper doll, item and inventory functions, timer APIs, UI widget APIs, and Settings implementation. The stock and timing tests run under Lua 5.1 with mock events. Live client semantics are tracked in the README.
