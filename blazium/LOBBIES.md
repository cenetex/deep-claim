# Blazium Scripted Lobbies for Deep Claim

Deep Claim uses a **4-player Blazium Scripted Lobby** (`blazium/lobby/main.luau`) matching the pattern proven in `moth`.

## How seats work
- Up to 4 signed-in players share one deterministic match seed (`seed`) and one ordered action log (`act` broadcasts).
- Empty seats are automatically filled by deterministic AI rival clans (`Lantern Hold`, `Copper Deep`, `Basalt Ring`, `Cinder Hall`), so a table can play immediately with 1, 2, 3, or 4 humans.
- No player IDs or free-text messages ever enter public lobby broadcasts. Only whitelisted actions and 4 dwarf stamp emotes (`mug`, `crack`, `sweat`, `gem`) are accepted.

## Publish the lobby pack
1. Set `blazium/game/game_uid` in `project.godot` to your Blazium project UID.
2. Publish the lobby pack with the Blazium CLI:
   ```sh
   chauffeur lobby status
   chauffeur lobby publish --dir blazium/lobby --type scripted
   chauffeur lobby status
   ```
3. In the Blazium dashboard, enable **Lobbies** and choose **Scripted** mode.

## Test the lobby offline
```sh
lua5.4 blazium/check-lobby.lua
```
