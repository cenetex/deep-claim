# Deep Claim

A mobile-friendly procedural dwarf mining simulator for 1 to 4 players, built for **[Blazium Engine](https://github.com/blazium-games/blazium)** with a 4-player **Blazium Scripted Lobby**.

> *"Every dig is a wager at the table: bid on the mountain, steal from the belt, and get out before the roof drops."*

## How to play

Each match runs **3 expeditions** into fresh procedural 5-layer mountains. Every expedition takes about 3 minutes and plays in four crisp phases:

1. **Survey & Bid (Euchre + Dou Dizhu + Tractor)**
   - Everyone antes into the **Guild Pot**.
   - Bid `2`, `3`, or **Delve Alone (4, 2x Pot)** to win the **Foreman's Lantern**.
   - The Foreman chooses the **Active Seam** (`Gold`, `Mithril`, `Obsidian`, or `Crystal`), promoting its Master Dwarf to **Right Bower (#1)** and its Sister Seam's Master to **Left Bower (#2)**.
   - The Foreman draws 3 hidden strata tiles and **seals 3 tiles inside the Layer-5 Vault** (hide Relics to defend, or Gas Pockets to trap claim-jumpers).
   - If the Foreman misses their bid quota, they are **Cave-In Euchred** — rivals split **2x the Pot**.

2. **Dig, Meld & Snatch (Rummy + Mahjong + Dou Dizhu + Cutaway Sim)**
   - Play a card each turn to send your named dwarf deeper into the painted cutaway mountain — mining ore veins, shoring roof pillars with **Brace** cards, or breaching water and magma pockets.
   - Group matching ranks (**Vein Trios**) or same-seam sequences (**Tunnel Runs**) onto your Minecart Rail to drop your **Slag**, or **Piggyback** matching ore onto a rival's exposed rail.
   - Every play drops a tile onto the **Tailings Belt**: rivals get a fast **SNATCH!** window to claim a **Pong** or **Motherlode Kong** (instant 10g Strike Royalty from each active rival + bonus draw + **2x Pot**).
   - Drop a **4-of-a-Kind Dynamite Bundle** or **Twin Magma Drill (Rocket)** to smash tempo, crack roof pillars, and **double the Pot** (up to 8x).

3. **Horn Knock & Bloody Collapse (Gin Rummy + Sichuan Mahjong)**
   - When your Slag drops to `10` or less at the start of a turn, pull the **Lift Horn** to escape early and claim the top Pot tier.
   - Beware the **Claim-Jump (Undercut)**: if a rival still underground holds `<= your Slag`, they steal your share plus a 20g bonus!
   - When the first clan escapes, the delve **keeps going** (**Bloody Collapse**). If Pillar 0 snaps, clans waiting at the lift (`Slag <= 12`) collect Rescue Damages from greedy clans caught holding heavy Rank-6 **Boulders**.

4. **Tavern Side-Claims & Assay Reveal (Tractor + Fan-Tan / Sic Bo)**
   - Before Turn 5 cracks the Layer-5 Vault, every clan (even escaped ones) can place a 10g side-claim: **Vault Gold**, **Foreman Fails**, **Roof Drops**, or **Hold Coins**.
   - The Turn-5 winner cracks the Vault one tile at a time (**2x** on buried Relics, **4x** if broken with a Blast!).

## Controls
- **Touch / Mouse:** Tap a card to lift/select, tap again to deselect, tap one of the 4 action buttons below to commit.
- **Keyboard:** `1–4` for contextual actions, `M` to mute sound, `Esc` to clear card selection.
- **Audio & Motion:** Sound starts silent until your first tap. Toggle `Motion: On/Off` in the footer to save your `reduced_motion` preference.

## Open in Blazium Engine
1. Install [Blazium Engine](https://github.com/blazium-games/blazium/releases) (or via `blazium-cli install latest-release`).
2. Open `project.godot` in Blazium Engine and press **F5** (runs offline Solo + 3 AI Clans immediately).
3. For live 4-player lobbies, see [blazium/LOBBIES.md](blazium/LOBBIES.md).

## Automated tests
- Structural, GDScript contract, Lua lobby, and UX/taste checks (runs anywhere with Python 3):
  ```sh
  python3 tests/verify_project.py
  ```
- Headless Blazium/Godot rules kernel tests:
  ```sh
  blazium --headless --path . -s res://tests/test_kernel.gd
  ```
- Standalone Lua lobby check:
  ```sh
  lua5.4 blazium/check-lobby.lua
  ```
