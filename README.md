# Deep Claim

A real-time **1 to 4 player Arcade Digging Battler** built with **[Blazium Engine](https://github.com/blazium-games/blazium)** and a 4-player **Blazium Scripted Lobby**.

> *"Dig fast, bump rivals for their loot, double the Guild Pot with dynamite, and recall up the Lift before the roof drops."*

## How to play

Every match is a **90-second brawl** inside a fresh procedural 16x10 subterranean mountain. Four dwarf clans ante into the shared **Guild Pot** and race to bank the most gold.

- **Move & Dig:** Drag/hold anywhere inside the mountain (touch or mouse), or use **WASD / Arrow keys**. Chain ore veins quickly to build a **Combo x2..x5** speed & gold streak.
- **4 Arcade Skills:**
  - **`SPACE / 1` — DASH:** Drill straight through rock. Slam into a rival to **BUMP** them (popping 35% of their carried ore onto the floor to **SNATCH!**) and trigger **Euchre Shutdown** bounties on the crowned **Foreman** leader. If you get bumped, hit **DASH** during your glowing teal recovery ring for a **Counter-Dash!**
  - **`Q / 2` — BRACE:** Build an oak timber arch (`+1 Roof Pillar`) and drop a lantern ward that speeds you up and slows rivals.
  - **`E / 3` — BLAST x2:** Drop a ticking Dynamite Keg (`1.15s` fuse) that blows open a 3x3 crater, scatters ore, cracks 2 Roof Pillars, and **doubles the Guild Pot** (up to `8x`).
  - **`R / 4` — RECALL:** Channel a `1.4s` Lift Horn anywhere to zip to the surface, bank your sack, and claim a **Pot Share** — unless a rival dashes into you mid-channel to **Claim-Jump (Undercut)** your haul!
- **Real-Time Cave Ecology:**
  - **Water** floods tunnels and leaves you **Soaked** — walk straight into **Magma** while Soaked to quench it into **Obsidian Glass (+35g)**!
  - **Plump-Helmet Fungus** makes you **Tipsy** for a burst of wild speed and dig power.
  - **Sealed Vault (42s):** The Layer-5 brass Vault opens at the bottom center — brawl over its **3 Relic Cores** for massive multiplied payouts!
  - **Bloody Collapse:** At Pillar 0 or the final 14s, ceiling boulders fall — get back to the surface Lift or Recall before you are crushed holding unbanked gold.

## Play & Publish
- **Live Browser Build (GitHub Pages):** https://cenetex.github.io/deep-claim/
- **Blazium Engine:** Open [project.godot](project.godot) in Blazium Engine and press **F5**.
- **Tests:**
  - `python3 tests/verify_project.py`
  - `lua5.4 blazium/check-lobby.lua`
  - `Blazium --headless --path . -s res://tests/test_kernel.gd`
