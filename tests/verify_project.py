#!/usr/bin/env python3
"""Fail-closed static, contract, shader, Lua lobby, and UX/taste verifier for Deep Claim (Arcade Digging Battler)."""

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
    check(len(gd_files) >= 7, f"Expected >=7 GDScript files, found {len(gd_files)}")

    class_methods: dict[str, set[str]] = {}
    class_consts: dict[str, set[str]] = {}

    for f in gd_files:
        txt = f.read_text(encoding="utf-8")
        rel = str(f.relative_to(ROOT))

        stripped = re.sub(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|#[^\n]*', '', txt)
        for open_c, close_c in [("(", ")"), ("[", "]"), ("{", "}")]:
            check(
                stripped.count(open_c) == stripped.count(close_c),
                f"Unbalanced {open_c}{close_c} in {rel}: {stripped.count(open_c)} vs {stripped.count(close_c)}",
            )

        for idx, line in enumerate(txt.splitlines(), 1):
            if line.startswith("    ") and not line.lstrip().startswith("#"):
                errors.append(f"Space indentation in GDScript {rel}:{idx}")

        cm = re.search(r'^class_name\s+(\w+)', txt, re.M)
        if cm:
            cname = cm.group(1)
            check(cname not in class_methods, f"Duplicate class_name {cname}")
            class_methods[cname] = set(re.findall(r'^(?:static\s+)?func\s+(\w+)\s*\(', txt, re.M))
            class_consts[cname] = set(re.findall(r'^const\s+(\w+)', txt, re.M))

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
    arena = read_text("scripts/ui/arena_canvas.gd")
    check("shader_type canvas_item;" in shader, "Shader missing shader_type canvas_item")
    check("void fragment()" in shader, "Shader missing void fragment()")
    declared = set(re.findall(r'uniform\s+\w+\s+(\w+)', shader))
    used = set(re.findall(r'set_shader_parameter\("(\w+)"', arena))
    for u in used:
        check(u in declared, f"ArenaCanvas sets undeclared shader uniform: {u}")


def verify_taste_and_ux_commandments() -> None:
    main_arcade = read_text("scripts/ui/main_arcade.gd")
    arena = read_text("scripts/ui/arena_canvas.gd")
    sfx = read_text("scripts/audio/dwarf_sfx.gd")

    # 1. Zero free-text chat, scrollboxes, or popups
    for bad_widget in ["LineEdit", "TextEdit", "CodeEdit", "ScrollContainer", "AcceptDialog", "ConfirmationDialog"]:
        check(bad_widget not in main_arcade, f"Forbidden UI widget {bad_widget} found in main_arcade.gd")

    # 2. Persisted reduced_motion setting & >=44px tap buttons & <=4 skills
    check("user://settings.cfg" in main_arcade and "reduced_motion" in main_arcade, "reduced_motion must be persisted")
    check("Vector2(0, 50)" in main_arcade or "Vector2(0, 48)" in main_arcade, "Skill buttons must enforce >=44px tap height")
    check("skill_buttons.append(dash_btn)" in main_arcade and "skill_buttons.append(boom_btn)" in main_arcade, "Skill dock must have crisp 2-button DASH + BOOM x2 controls")

    # 3. Silent until first player gesture
    check("unlocked: bool = false" in sfx and "unlock_on_gesture" in sfx, "Audio must start silent until player gesture")

    # 4. Zero non-ASCII tofu glyphs in rendered UI string literals
    for ui_rel in ["scripts/core/arena_sim.gd", "scripts/ui/arena_canvas.gd", "scripts/ui/main_arcade.gd"]:
        ui_txt = read_text(ui_rel)
        for idx, line in enumerate(ui_txt.splitlines(), 1):
            code_part = line.split("#", 1)[0]
            for lit in re.findall(r'"(?:\\.|[^"\\])*"', code_part):
                bad = [c for c in lit if ord(c) > 127]
                check(not bad, f"Non-ASCII glyph {bad} in UI string {ui_rel}:{idx}")

    # 5. Zero banned AI-slop phrases across all GDScript files
    for f in sorted((ROOT / "scripts").rglob("*.gd")):
        low = f.read_text(encoding="utf-8").lower()
        for phrase in ["as if", "seems to", "meant for"]:
            check(phrase not in low, f"Banned slop phrase '{phrase}' in {f.relative_to(ROOT)}")

    # 6. Zero per-frame RNG inside ArenaCanvas._draw()
    draw_idx = arena.find("func _draw(")
    if draw_idx != -1:
        check("DeepRng.new" not in arena[draw_idx:], "ArenaCanvas._draw() must not instantiate DeepRng per frame")


def verify_lua_lobby_contract() -> None:
    luau = read_text("blazium/lobby/main.luau")
    for cb in [
        "_on_lobby_created", "_can_peer_join", "_on_peer_joined",
        "_on_peer_leave", "_on_lobby_tick", "_can_peer_action", "on_action",
    ]:
        check(f"function {cb}(" in luau, f"Blazium lobby missing callback: {cb}")

    for bcast in re.findall(r'lobby:broadcast\([^)]*\{[^}]*\}', luau, re.S):
        for leak in ["user_id", "peer_id", "seat.id"]:
            check(leak not in bcast, f"Privacy violation: {leak} in lobby:broadcast")

    luau_actions = set(re.findall(r'(\w+)\s*=\s*true', luau))
    expected = {"move", "dash", "brace", "blast", "recall", "restart"}
    missing = expected - luau_actions
    check(not missing, f"Luau ALLOWED_TYPES missing arcade actions: {sorted(missing)}")


def main() -> int:
    verify_res_paths()
    verify_gdscript_contracts()
    verify_shader_uniforms()
    verify_taste_and_ux_commandments()
    verify_lua_lobby_contract()

    if errors:
        for e in errors:
            print(f"FAIL: {e}", file=sys.stderr)
        return 1

    print("ok: Deep Claim Arcade project structure, GDScript contracts, shader uniforms, UX/taste rules, and Lua lobby verified")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
