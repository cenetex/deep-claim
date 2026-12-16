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
