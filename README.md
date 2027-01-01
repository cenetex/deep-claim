# Deep Claim

A 60-second **1 to 4 player Arcade Digging Battler** built with **[Blazium Engine](https://github.com/blazium-games/blazium)**.

## How to play (3 seconds)
- **Drag anywhere** (or **WASD / Arrows**) to dig gold and gems.
- Bring your bulging gold sack back up to the glowing **`LIFT`** at the top to bank it and claim a slice of the **`POT`**.
- **`DASH`** (`Space`) — blast through rock and smash rivals to scatter their gold! Smash the crowned leader for a bounty.
- **`BOOM x2`** (`E`) — drop a bomb that blows open a crater and **doubles the Pot** (`x2` → `x4` → `x8`).
- At **0:30**, the bottom **`VAULT`** unlocks for a 4-way brawl before the final 10-second roof collapse!

## Play & Tests
- **Browser build (GitHub Pages):** https://cenetex.github.io/deep-claim/
- **Blazium Engine:** Open [project.godot](project.godot) and press **F5**.
- **Tests:** `python3 tests/verify_project.py`, `lua5.4 blazium/check-lobby.lua`, `Blazium --headless --path . -s res://tests/test_kernel.gd`

### Comparing releases

Use Blazium **0.6.927** on Linux x86-64, the version pinned in both workflows.
After importing the project run the original same-build tests and the cross-release check separately.

```sh
Blazium --headless --path . --import
Blazium --headless --path . -s res://tests/test_kernel.gd
Blazium --headless --path . -s res://tests/check_replays.gd
```

The four bot fixtures in `tests/matches.json` specify every external input (seed, no human seats,
50 ms steps) and the winning seat. Entry zero records the opening state. Each following entry
is a digest after that tick, including the grid, timers, AI state and generator state. A mismatch
reports the seed and first changed tick. The checker also tests a one-tile change at tick 7.

For an intentional rule change, review the first difference before regenerating with
`Blazium --headless --path . -s res://tests/check_replays.gd -- --write`.
Run the normal check again and include the fixture diff and reason in the rules PR.
The CI and publish jobs only read fixtures.

After a Web export, run `node tests/check-web.cjs dist/blazium/web` with Playwright 1.62.1 and
Chromium installed. The check serves the export only on loopback. It waits for a rendered BOOM
button, presses E and checks that the control switches to its cooldown state. Both workflows
perform this check before uploading a Web build.
