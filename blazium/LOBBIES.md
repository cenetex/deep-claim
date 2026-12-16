# Blazium Publishing & Scripted Lobbies for Deep Claim

Deep Claim runs in any desktop or mobile browser and uses a **4-player Blazium Scripted Lobby** (`blazium/lobby/main.luau`).

## Play in your browser
- **GitHub Pages (latest `main`)**: `https://cenetex.github.io/deep-claim/`
  Every push to `main` runs the test suite, exports the non-threaded Web build with Blazium Engine, and deploys it to GitHub Pages.
- **Blazium Games**: Every version tag (`vX.Y.Z`) exports the Web build, uploads it to Blazium Games, and publishes the Scripted Lobby pack.

## How seats work
- Up to 4 signed-in players share one deterministic match seed (`seed`) and one ordered action log (`act` broadcasts).
- Empty seats are filled by deterministic AI rival clans (`Lantern Hold`, `Copper Deep`, `Basalt Ring`, `Cinder Hall`), so a table can start right away with 1, 2, 3, or 4 humans.
- No player IDs or free-text messages enter public lobby broadcasts. Only whitelisted actions and 4 dwarf stamp emotes (`mug`, `crack`, `sweat`, `gem`) are accepted.

## One-time Blazium setup
1. Create the **Deep Claim** game entry in the Blazium Games dashboard.
2. Copy its Game UID into `blazium/game/game_uid` in `project.godot` (commit this change when ready for live multiplayer).
3. In the Blazium dashboard, enable **Lobbies** and select **Scripted** mode (deploy keys cannot enable Scripted mode for the first time).
4. Copy the whole deploy key box from the Blazium dashboard to your clipboard and run:
   ```sh
   ./blazium/save-key.sh
   ```
   This checks the key with `@blazium-games/cli`, saves `BLAZIUM_ACCESS_TOKEN` and `BLAZIUM_SECRET_KEY` as GitHub Actions secrets on `cenetex/deep-claim`, and clears your clipboard without printing the key.

## Release a new version to Blazium
Tag a release on `main` and push the tag:
```sh
git tag v0.1.0
git push --tags
```
GitHub Actions (`.github/workflows/blazium.yml`) will:
1. Run `python3 tests/verify_project.py`, `lua5.4 blazium/check-lobby.lua`, and `Blazium --headless --path . -s res://tests/test_kernel.gd`.
2. Export the `Web` preset to `dist/blazium/web/index.html`.
3. Generate `dist/blazium/web/addfiles.yml` with every exported file via `node blazium/gen-addfiles.mjs`.
4. Upload the Web build to Blazium Games and publish `blazium/lobby`.

After the first upload, open the Blazium owner dashboard to confirm **Scripted** lobby mode and pin the browser build.

## Manual local upload (optional)
If you exported the `Web` preset locally into `dist/blazium/web/`:
1. Copy the Blazium deploy key box to your clipboard.
2. Run:
   ```sh
   ./blazium/upload.sh 0.1.0
   ```
   This regenerates `dist/blazium/web/addfiles.yml`, verifies the key, uploads the Web build, publishes `blazium/lobby`, and clears your clipboard.

## Run offline checks
```sh
python3 tests/verify_project.py
lua5.4 blazium/check-lobby.lua
Blazium --headless --path . -s res://tests/test_kernel.gd
```
