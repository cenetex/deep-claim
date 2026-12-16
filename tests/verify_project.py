#!/usr/bin/env python3
"""Fail-closed static, contract, shader, Lua lobby, and UX/taste verifier for Deep Claim."""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
errors: list[str] = []


def check(cond: bool, msg: str) -> None:
    if not cond:
        errors.append(msg)


def read_text(rel: str) -> str:
    p = ROOT / rel
    if not p.exists():
        errors.append(f"Missing required file: {rel}")
        return ""
    return p.read_text(encoding="utf-8")


def verify_res_paths() -> None:
    files = list(ROOT.rglob("*.gd")) + list(ROOT.rglob("*.tscn")) + [ROOT / "project.godot"]
    for f in files:
        if not f.exists():
            continue
        txt = f.read_text(encoding="utf-8")
        for m in re.finditer(r'res://([A-Za-z0-9_./-]+)', txt):
            target = ROOT / m.group(1)
            check(target.exists(), f"Broken res:// reference in {f.relative_to(ROOT)}: res://{m.group(1)}")


def verify_gdscript_contracts() -> None:
    gd_files = sorted(ROOT.rglob("*.gd"))
    check(len(gd_files) >= 10, f"Expected >=10 GDScript files, found {len(gd_files)}")

    class_methods: dict[str, set[str]] = {}
    class_consts: dict[str, set[str]] = {}

    for f in gd_files:
        txt = f.read_text(encoding="utf-8")
        rel = str(f.relative_to(ROOT))

        # Check balanced delimiters outside comments and string literals
        # Match strings first so '#' inside color/format strings is never treated as a comment
        stripped = re.sub(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|#[^\n]*', '', txt)
        for open_c, close_c in [("(", ")"), ("[", "]"), ("{", "}")]:
            check(
                stripped.count(open_c) == stripped.count(close_c),
                f"Unbalanced {open_c}{close_c} in {rel}: {stripped.count(open_c)} vs {stripped.count(close_c)}",
            )

        # No space-indented code lines (GDScript prefers tabs consistently)
        for idx, line in enumerate(txt.splitlines(), 1):
            if line.startswith("    ") and not line.lstrip().startswith("#"):
                errors.append(f"Space indentation in GDScript {rel}:{idx}")

        cm = re.search(r'^class_name\s+(\w+)', txt, re.M)
        if cm:
            cname = cm.group(1)
            check(cname not in class_methods, f"Duplicate class_name {cname}")
            class_methods[cname] = set(re.findall(r'^(?:static\s+)?func\s+(\w+)\s*\(', txt, re.M))
            class_consts[cname] = set(re.findall(r'^const\s+(\w+)', txt, re.M))

    # Verify cross-class static calls and constant accesses
    for f in gd_files:
        txt = f.read_text(encoding="utf-8")
        rel = str(f.relative_to(ROOT))
        for cname, methods in class_methods.items():
            for m in re.finditer(rf'\b{cname}\.(\w+)\s*\(', txt):
                fn = m.group(1)
                if fn != "new":
                    check(fn in methods, f"Unknown call {cname}.{fn}() in {rel}")
            for m in re.finditer(rf'\b{cname}\.([A-Z][A-Z0-9_]+)\b', txt):
                const_name = m.group(1)
                check(const_name in class_consts[cname], f"Unknown const {cname}.{const_name} in {rel}")


def verify_shader_uniforms() -> None:
    shader = read_text("shaders/lantern_diorama.gdshader")
    diorama = read_text("scripts/ui/mountain_diorama.gd")
    check("shader_type canvas_item;" in shader, "Shader missing shader_type canvas_item")
    check("void fragment()" in shader, "Shader missing void fragment()")
    declared = set(re.findall(r'uniform\s+\w+\s+(\w+)', shader))
    used = set(re.findall(r'set_shader_parameter\("(\w+)"', diorama))
    for u in used:
        check(u in declared, f"MountainDiorama sets undeclared shader uniform: {u}")


def verify_taste_and_ux_commandments() -> None:
    main_table = read_text("scripts/ui/main_table.gd")
    diorama = read_text("scripts/ui/mountain_diorama.gd")
    card_view = read_text("scripts/ui/card_view.gd")
    rules = read_text("scripts/core/rules_kernel.gd")
    sfx = read_text("scripts/audio/dwarf_sfx.gd")

    # 1. Zero free-text chat widgets, zero scrollboxes, zero popups (COMMANDMENTS #11, #16, #40)
    for bad_widget in ["LineEdit", "TextEdit", "CodeEdit", "ScrollContainer", "PopupPanel", "AcceptDialog", "ConfirmationDialog"]:
        check(bad_widget not in main_table, f"Forbidden UI widget {bad_widget} found in main_table.gd")

    # 2. Persisted reduced_motion setting (UX_GUIDE §5.5)
    check("user://settings.cfg" in main_table and "reduced_motion" in main_table, "reduced_motion must be persisted")

    # 3. Minimum 44px mobile tap targets & max 4 contextual buttons
    check("Vector2(0, 44)" in main_table or "Vector2(0, 46)" in main_table, "Action buttons must enforce >=44px tap height")
    check("for i in range(4):" in main_table, "Action bar must be capped at 4 buttons")
    # 3b. No unsupported emoji/geometric Unicode glyphs (>0x7F) in rendered UI string literals
    for ui_rel in [
        "scripts/core/card_defs.gd",
        "scripts/core/rules_kernel.gd",
        "scripts/ui/card_view.gd",
        "scripts/ui/main_table.gd",
        "scripts/ui/mountain_diorama.gd",
    ]:
        ui_txt = read_text(ui_rel)
        for idx, line in enumerate(ui_txt.splitlines(), 1):
            code_part = line.split("#", 1)[0]
            for lit in re.findall(r'"(?:\\.|[^"\\])*"', code_part):
                bad = [c for c in lit if ord(c) > 127]
                check(not bad, f"Non-ASCII glyph {bad} in UI string literal {ui_rel}:{idx} (renders as tofu on Web)")

    # 4. Silent until first player gesture + pot_double brass fanfare (COMMANDMENTS #39)
    check("unlocked: bool = false" in sfx and "unlock_on_gesture" in sfx, "Audio must start silent until player gesture")
    check('"pot_double"' in sfx, "DwarfSfx must include pot_double fanfare cue")

    # 5. Polish & optimization invariants
    check("get_trick_summary" in rules, "RulesKernel must expose get_trick_summary()")
    check("spawn_callout" in diorama, "MountainDiorama must support floating callouts")
    check("set_fan_tilt" in card_view, "CardView must support fanned angle tilt")
    check("LANDSCAPE_ASPECT" in main_table, "MainTable must support responsive portrait/landscape layout")
    draw_block = diorama.split("func _draw() -> void:", 1)[-1]
    check("DeepRng.new" not in draw_block, "MountainDiorama._draw() must not instantiate RNG per frame")

    # 6. Zero banned AI-slop phrases in any GDScript UI/game copy
    for gd in sorted((ROOT / "scripts").rglob("*.gd")):
        txt = gd.read_text(encoding="utf-8").lower()
        for phrase in ["as if", "seems to", "meant for"]:
            check(phrase not in txt, f"Banned slop phrase '{phrase}' found in {gd.relative_to(ROOT)}")


def verify_lua_lobby_contract() -> None:
    luau = read_text("blazium/lobby/main.luau")
    required_callbacks = [
        "_on_lobby_created",
        "_can_peer_join",
        "_on_peer_joined",
        "_on_peer_leave",
        "_on_lobby_tick",
        "_can_peer_action",
        "on_action",
    ]
    for cb in required_callbacks:
        check(f"function {cb}(" in luau, f"Blazium lobby missing callback: {cb}")

    # Privacy check: never broadcast user_id or peer_id
    for bcast in re.findall(r'lobby:broadcast\([^)]*\{[^}]*\}', luau, re.S):
        for leak in ["user_id", "peer_id", "seat.id"]:
            check(leak not in bcast, f"Privacy violation: {leak} in lobby:broadcast")

    # Verify all RulesKernel actions are allowed in Luau lobby
    luau_actions = set(re.findall(r'(\w+)\s*=\s*true', luau))
    expected = {
        "bid_pass", "bid_claim", "pick_seam", "bury_vault", "play_card",
        "meld", "layoff", "fish_belt", "sound_horn", "blast_bomb",
        "snatch_pong", "snatch_kong", "snatch_skip", "bet_gold",
        "bet_euchre", "bet_collapse", "bet_none", "assay_next",
        "next_expedition", "emote",
    }
    missing = expected - luau_actions
    check(not missing, f"Luau ALLOWED_TYPES missing kernel actions: {sorted(missing)}")


def verify_rng_math_parity() -> None:
    """Confirm Mulberry32 32-bit unsigned multiplication never overflows signed 64-bit ints."""
    def imul32(a: int, b: int) -> int:
        a_lo, a_hi = a & 0xFFFF, (a >> 16) & 0xFFFF
        b_lo, b_hi = b & 0xFFFF, (b >> 16) & 0xFFFF
        return ((a_lo * b_lo) + (((a_hi * b_lo + a_lo * b_hi) & 0xFFFF) << 16)) & 0xFFFFFFFF

    for a, b in [(0xFFFFFFFF, 0xFFFFFFFF), (0x6D2B79F5, 61), (0x811C9DC5, 0x01000193)]:
        check(imul32(a, b) == ((a * b) & 0xFFFFFFFF), f"imul32 mismatch for {hex(a)} * {hex(b)}")


def main() -> int:
    verify_res_paths()
    verify_gdscript_contracts()
    verify_shader_uniforms()
    verify_taste_and_ux_commandments()
    verify_lua_lobby_contract()
    verify_rng_math_parity()

    if errors:
        for e in errors:
            print(f"FAIL: {e}", file=sys.stderr)
        return 1

    print("ok: Deep Claim project structure, GDScript contracts, shader uniforms, UX/taste rules, Lua lobby, and RNG math verified")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
