#!/usr/bin/env python3
"""Check GDScript calls and .tscn properties against the Godot class reference.

`tools/validate_project.py` checks structure; this checks *the engine API*, which
is what actually produces "Parse Error / Invalid call" messages in the editor.

The Godot class reference (`doc/classes/*.xml`) ships with the engine source, so
it is a precise, offline source of truth for which methods, properties, signals
and constants each class has — including the inheritance chain.

Usage:
    python3 tools/check_api.py [--docs /path/to/godot/doc/classes]

If `--docs` is omitted the script falls back to the committed index
`tools/godot_api_4_7.json` (built from 4.7.2-stable by
`tools/sync_api_index.py`), so the check works on any checkout. Pass `--docs`
to check against a different engine version's class reference.

Checks:
  * `self`-level method calls exist in the script's own class or its ancestors
  * `ClassName.method(...)` calls use a real class + a real static method
  * global scope functions (print, preload, randi, ...) exist
  * `.tscn` node properties are members of that node type's class chain
  * `@onready var x: SomeType = $Node` types match the scene's node type
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# GDScript keywords / constructs that look like calls but are not.
NOT_METHODS = {
    "if", "elif", "while", "for", "return", "match", "func", "and", "or", "not",
    "in", "is", "as", "pass", "break", "continue", "var", "const", "class",
    "extends", "signal", "enum", "await", "super", "self", "when", "assert",
}

# Type casts that are constructors (`Color(...)`, `Vector3(...)`) — always fine.
BUILTIN_TYPES = {
    "bool", "int", "float", "String", "StringName", "NodePath", "Vector2",
    "Vector2i", "Vector3", "Vector3i", "Vector4", "Rect2", "Rect2i", "Transform2D",
    "Transform3D", "Basis", "Quaternion", "Color", "Plane", "AABB", "Projection",
    "Callable", "Signal", "Dictionary", "Array", "PackedByteArray",
    "PackedInt32Array", "PackedInt64Array", "PackedFloat32Array",
    "PackedFloat64Array", "PackedStringArray", "PackedVector2Array",
    "PackedVector3Array", "PackedVector4Array", "PackedColorArray",
}


COMMITTED_INDEX = ROOT / "tools" / "godot_api_4_7.json"


def load_index(path: Path) -> dict[str, dict]:
    """Load a tools/godot_api_<minor>.json index."""
    raw = json.loads(path.read_text())
    return {name: {"inherit": info["inherit"],
                   "methods": set(info["methods"]),
                   "members": set(info["members"]),
                   "signals": set(info["signals"]),
                   "constants": set(info["constants"]),
                   "constant_values": dict(info.get("constant_values", {}))}
            for name, info in raw.items()}


def load_docs(docs: Path) -> dict[str, dict]:
    """class -> {inherit, methods, members, signals, constants}"""
    if docs.is_file():
        return load_index(docs)
    classes: dict[str, dict] = {}
    for xml in docs.glob("*.xml"):
        try:
            root = ET.parse(xml).getroot()
        except ET.ParseError:
            continue
        # The document element is itself the <class>.
        for node in [root] + [c for c in root if c.tag == "class"]:
            if node.tag != "class":
                continue
            name = node.get("name", "")
            info = {
                "inherit": node.get("inherits", "") or "",
                "methods": set(),
                "members": set(),
                "signals": set(),
                "constants": set(),
            "constant_values": {},
            }
            # <methods>/<members>/<signals>/<constants> are container elements.
            for child in node:
                tag = child.tag
                if tag in ("methods", "members", "signals", "constants"):
                    kind = {"methods": "methods", "members": "members",
                            "signals": "signals", "constants": "constants"}[tag]
                    for item in child:
                        info[kind].add(item.get("name", ""))
                        if tag == "constants":
                            info.setdefault("constant_values", {})[
                                item.get("name", "")] = item.get("value")
                elif tag in ("method", "member", "signal", "constant"):
                    info[tag + "s"].add(child.get("name", ""))
            classes[name] = info
    return classes


def chain(classes: dict[str, dict], name: str) -> list[str]:
    out, seen = [], set()
    cur = name
    while cur and cur in classes and cur not in seen:
        seen.add(cur)
        out.append(cur)
        cur = classes[cur]["inherit"]
    return out


def has(classes: dict[str, dict], cls: str, kind: str, name: str) -> bool:
    return any(name in classes[c][kind] for c in chain(classes, cls))


# --------------------------------------------------------------------------
# GDScript scanning
# --------------------------------------------------------------------------

def strip_script(text: str) -> str:
    """Blank out comments and string literals, keeping line numbers intact."""
    out = []
    for line in text.split("\n"):
        res, i, n = [], 0, len(line)
        quote = ""
        while i < n:
            ch = line[i]
            if quote:
                if ch == "\\":
                    res.append("  ")
                    i += 2
                    continue
                if ch == quote:
                    quote = ""
                res.append(" ")
            elif ch in "\"'":
                quote = ch
                res.append(" ")
            elif ch == "#":
                res.append(" " * (n - i))
                break
            else:
                res.append(ch)
            i += 1
        out.append("".join(res))
    return "\n".join(out)


# The `(?<!\b(?:if|elif|while|match|return)\s+)` guard: `else (` is a language
# keyword followed by a parenthesised expression, never a method call, but the
# old pattern read it as one and resolved a call to `else()` on Area3D.
CALL_RE = re.compile(r"(?<![\w.$])([A-Za-z_]\w*)\s*\(")
KEYWORDS = ("if", "elif", "while", "match", "return", "and", "or", "not", "else",
            "for", "in", "await", "assert")
QUALIFIED_RE = re.compile(r"(?<![\w.])([A-Z]\w*)\.([a-z_]\w*)\s*\(")
FUNC_RE = re.compile(r"^\s*(?:static\s+)?func\s+([A-Za-z_]\w*)")
SIGNAL_DECL_RE = re.compile(r"^\s*signal\s+([A-Za-z_]\w*)")
VAR_RE = re.compile(r"^\s*(?:static\s+)?var\s+([A-Za-z_]\w*)\s*(?::\s*([\w\[\]]+))?")
CONST_RE = re.compile(r"^\s*const\s+([A-Za-z_]\w*)")
ENUM_MEMBER_RE = re.compile(r"^\s*(?:enum\s+)?[A-Z]\w*\s*=\s*")
ONREADY_RE = re.compile(
    r"^\s*@onready\s+var\s+([A-Za-z_]\w*)\s*:\s*([\w\[\]]+)\s*=\s*\$([\w/]+)")
EXTENDS_RE = re.compile(r"^\s*extends\s+([\w\"':]+)", re.M)
CLASSNAME_RE = re.compile(r"^\s*class_name\s+([A-Za-z_]\w*)", re.M)


def local_names(text: str) -> set[str]:
    """Functions, variables, params, signals and consts declared in the file."""
    names: set[str] = set()
    for line in text.split("\n"):
        for rx in (FUNC_RE, SIGNAL_DECL_RE, VAR_RE, CONST_RE):
            m = rx.match(line)
            if m:
                names.add(m.group(1))
        # lambda params / func params: `func f(a: int, b := 2)`
        m = re.match(r"^\s*func\s+\w+\s*\(([^)]*)\)", line)
        if m:
            for part in m.group(1).split(","):
                part = part.strip()
                if part:
                    names.add(re.split(r"[:=]", part)[0].strip())
        # for-loop variables
        m = re.match(r"^\s*for\s+([A-Za-z_]\w*)", line)
        if m:
            names.add(m.group(1))
        # typed local declarations mid-block
        m = re.match(r"^\s*(?:var|const)\s+([A-Za-z_]\w*)", line)
        if m:
            names.add(m.group(1))
    return names


def script_class_map() -> dict[str, str]:
    """class_name -> res:// path (so `extends Player` resolves)."""
    out = {}
    for p in (ROOT / "scripts").glob("*.gd"):
        m = CLASSNAME_RE.search(p.read_text())
        if m:
            out[m.group(1)] = f"res://scripts/{p.name}"
    return out


def typed_declarations(raw: str) -> dict[str, str]:
    """name -> declared type, for `var x: T`, `@onready var`, and `const`.

    Only explicitly typed ones: an untyped `var` is inferred by the compiler,
    and guessing at that here would report errors Godot does not.
    """
    out: dict[str, str] = {}
    for m in re.finditer(
            r"^\s*(?:@onready\s+)?(?:var|const)\s+([A-Za-z_]\w*)\s*:\s*"
            r"([A-Za-z_]\w*)(\[[^\]]*\])?", raw, re.M):
        name, type_name, container = m.group(1), m.group(2), m.group(3)
        if container and type_name in ("Array", "Dictionary"):
            continue  # element type, not the container's own type
        out.setdefault(name, type_name)
    return out


def check_member_access(path: Path, raw: str, classes: dict[str, dict],
                        msgs: list[str]) -> None:
    """`value.member` where `value` has a declared type must be a real member.

    This is the check that was missing when `_attack_anim` became a String: the
    code still asked it for `.frame_count`, and the engine rejected the whole
    script with `Cannot find member "frame_count" in base "String"`.
    """
    rel = path.relative_to(ROOT)
    typed = typed_declarations(raw)
    # Deliberately only explicit `var x: T` / `const x: T`. Parameter and
    # `:=` inference are per-function, and treating them file-wide reported
    # a ColorRect local as a ProgressBar because another function had a
    # ProgressBar parameter with the same name.
    if not typed:
        return
    text = strip_script(raw)
    for line_no, line in enumerate(text.split("\n"), 1):
        code = line.split("#", 1)[0]
        for m in re.finditer(r"(?<![\w.$])([A-Za-z_]\w*)\.([A-Za-z_]\w*)\b(\s*\()?",
                             code):
            var, member, called = m.group(1), m.group(2), m.group(3)
            type_name = typed.get(var)
            if type_name is None or type_name not in classes:
                continue
            if called:
                continue  # method calls are covered by check_script
            # Members live on ancestors too (`position`, `flip_h`, `light_energy`
            # are Node3D / SpriteBase3D / Light3D), so search the whole chain.
            if has(classes, type_name, "members", member):
                continue
            if has(classes, type_name, "methods", member):
                continue  # referenced as a Callable, not called
            if has(classes, type_name, "signals", member):
                continue
            if has(classes, type_name, "constants", member):
                continue
            msgs.append(
                f"{rel}:{line_no}: {var}.{member} - '{member}' is not a member of "
                f"{type_name} (declared for '{var}')")


def check_enum_constants(path: Path, raw: str, classes: dict[str, dict],
                         msgs: list[str]) -> None:
    """`EngineClass.CONSTANT` must be a real constant of that class.

    `Animation.TYPE_VALUE` is fine; so is any name in the index. This exists
    because a hand-copied integer constant (`TYPE_VALUE = 2`, which is actually
    TYPE_ROTATION_3D) type-checked, linted, and only failed inside the engine at
    runtime with "Condition t->type != TYPE_VALUE is true".
    """
    rel = path.relative_to(ROOT)
    for line_no, line in enumerate(strip_script(raw).split("\n"), 1):
        for m in re.finditer(r"(?<![\w.$])([A-Z]\w*)\.([A-Z][A-Z0-9_]*)\b", line):
            cls, const = m.group(1), m.group(2)
            if cls in BUILTIN_TYPES or cls not in classes:
                continue
            if not has(classes, cls, "constants", const):
                msgs.append(f"{rel}:{line_no}: {cls}.{const} is not a constant of {cls}")


# An int literal handed to an engine call that expects an enum is almost always
# a guessed enum value. Four such guesses shipped and one broke at runtime.
ENUM_PARAMS = {
    ("Animation", "add_track"): {0},
    ("Animation", "find_track"): {1},
    ("Animation", "track_set_interpolation_type"): {1},
    ("Animation", "value_track_set_update_mode"): {1},
}
def _call_arguments(line: str, start: int) -> list[str]:
    """Split the argument list of a call whose '(' is at `start`.

    Parenthesis-matched, because a plain regex stops at the first ')' and so
    mis-splits `find_track(NodePath(x + ":frame"), 2)`.
    """
    depth, i, n = 0, start, len(line)
    args: list[str] = []
    current: list[str] = []
    in_string = False
    while i < n:
        ch = line[i]
        if ch == '"':
            in_string = not in_string
        if not in_string:
            if ch == "(":
                depth += 1
                if depth == 1:
                    i += 1
                    continue
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    args.append("".join(current))
                    break
            elif ch == "," and depth == 1:
                args.append("".join(current))
                current = []
                i += 1
                continue
        current.append(ch)
        i += 1
    return [a.strip() for a in args if a.strip()]


def check_enum_literals(path: Path, raw: str, classes: dict[str, dict],
                        by_class: dict[str, str], msgs: list[str]) -> None:
    """Reject a bare integer where an engine call expects an enum.

    Locals built as `var anim := Animation.new()` are resolved so the check
    knows which class the call belongs to.
    """
    rel = path.relative_to(ROOT)
    text = strip_script(raw)
    typed: dict[str, str] = {}
    for m in re.finditer(r"var\s+([A-Za-z_]\w*)\s*(?::\s*([A-Za-z_]\w*))?\s*"
                         r":?=\s*([A-Za-z_]\w*)\.new\(", text):
        name, declared, built = m.groups()
        cls = declared or built
        if cls in classes:
            typed[name] = cls
    if not typed:
        return
    for line_no, line in enumerate(text.split("\n"), 1):
        for m in re.finditer(r"(?<![\w.])([a-z_]\w*)\.([a-z_]\w*)\s*\(", line):
            var, meth = m.group(1), m.group(2)
            cls = typed.get(var)
            if cls is None:
                continue
            positions = ENUM_PARAMS.get((cls, meth))
            if not positions:
                continue
            args = _call_arguments(line, m.end() - 1)
            for pos in positions:
                if pos >= len(args):
                    continue
                if re.fullmatch(r"-?\d+", args[pos]):
                    msgs.append(
                        f"{rel}:{line_no}: {var}.{meth}() argument {pos + 1} is the "
                        f"bare integer {args[pos]}; use a named engine constant "
                        f"(a guessed enum value fails only at runtime)")


def check_enum_casts(path: Path, raw: str, msgs: list[str]) -> None:
    """Catch the shapes that raise INT_AS_ENUM_WITHOUT_CAST on load.

    The engine only reports this once a script is compiled, which means the
    user finds it before we do. Two shapes cause it here:

    1. An untyped `Array`, `Dictionary` or untyped loop variable holds Variants,
       so any value read out of it is an `int` as far as the analyzer knows.
       Passing that to a parameter declared as an engine enum warns.
    2. A `const` Dictionary literal is folded at parse time: `CONST["x"]` is
       typed `int`, not as whatever enum constant was stored in it.

    So: a key read out of an untyped container must be cast (`... as Key`)
    before it reaches a `Key` parameter.
    """
    code = re.sub(r"(?m)(?<!\\)#.*$", "", raw)
    lines = code.splitlines()
    for i, line in enumerate(lines, 1):
        stripped = line.strip()
        if stripped.startswith("#") or not stripped:
            continue
        # Un-parenthesised use of a container read as an argument, e.g.
        # _just_pressed("dash", VERB_KEYS["dash"]) with no cast.
        for m in re.finditer(r'(\w+)\[\s*"[\w]+"\s*\]', stripped):
            # Only a const Dictionary folds to `int`. A local `span["x0"]` is
            # untyped Variant, which is a different (and benign) case - flagging
            # it would fail a plain float read-out of a struct.
            const_names = set(re.findall(r"^const (\w+)\s*:", code, re.M))
            if m.group(1) not in const_names:
                continue
            expr = m.group(0)
            after = stripped[m.end():]
            if re.match(r"\s*as\s+\w+", after):
                continue
            # Only a problem when it lands straight in a call argument.
            before = stripped[:m.start()]
            if "(" in before and ("," in before or before.rstrip().endswith("(")):
                msgs.append(
                    f"{path.name}:{i}: {expr} is read from a const Dictionary, "
                    f"so it is typed int - cast it with `as Key` (or route it "
                    f"through _verb_fallback_key) or the engine warns "
                    f"INT_AS_ENUM_WITHOUT_CAST on load")
    # An untyped loop variable passed to a Key parameter. The loop and the call
    # need not share a line, so walk the blank-line-separated block.
    for i, line in enumerate(lines):
        m = re.match(r"\s*for\s+(\w+)\s+in\s+[\w\.]+\s*:", line)
        if not m:
            continue
        var = m.group(1)
        for j in range(i + 1, min(i + 6, len(lines))):
            call = re.search(
                rf"is_physical_key_pressed\(\s*{var}\s*\)", lines[j])
            if call is None:
                continue
            msgs.append(
                f"{path.name}:{j + 1}: loop variable '{var}' is an untyped "
                f"Variant and is passed to a Key parameter - cast it with "
                f"`as Key`")
            break


def check_shadowing(path: Path, raw: str, msgs: list[str]) -> None:
    """A local must not reuse the name of a function or an existing member.

    Godot warns (SHADOWED_VARIABLE) and GDScript resolution then silently
    prefers the local, so `var clip := _read_clip(...)` inside a class that also
    has `func clip()` reads like a bug even when it happens to work.
    """
    rel = path.relative_to(ROOT)
    funcs = set(re.findall(r"^func\s+([A-Za-z_]\w*)", raw, re.M))
    for line_no, line in enumerate(raw.split("\n"), 1):
        m = re.match(r"\s*(?:@onready\s+)?(?:var|const)\s+([A-Za-z_]\w*)", line)
        if not m:
            continue
        name = m.group(1)
        if name in funcs:
            msgs.append(f"{rel}:{line_no}: local '{name}' shadows the function "
                        f"{name}() in the same class")


def _signal_is_connected(name: str) -> bool:
    """Is `name` connected anywhere - .connect(), a tscn [connection], or a lambda?"""
    patterns = (
        rf"\.{re.escape(name)}\.connect\(",
        rf"connect\(\s*\"{re.escape(name)}\"",
        rf'\[connection[^\]]*signal="[^"]*{re.escape(name)}"',
        rf'signal="{re.escape(name)}"',
    )
    for path in list((ROOT / "scripts").glob("*.gd")) + \
            list((ROOT / "scenes").glob("*.tscn")):
        text = path.read_text()
        for pat in patterns:
            if re.search(pat, text):
                return True
    return False


def check_null_guards(path: Path, raw: str, msgs: list[str]) -> None:
    """A String compared to null is never null. GDScript will not warn.

    `var _hit_anim: String` is "" when its art is missing, never null, so
    `if _hit_anim == null: return` is dead code and the "no art, do nothing"
    guard silently does nothing. The flinch then played an empty clip name -
    harmless by luck here, a crash in the general case.

    Only String and Array/Dictionary-free built-in types are checked: a
    `Node`-ish `== null` is correct and common.
    """
    rel = path.relative_to(ROOT)
    text = raw
    typed: dict[str, str] = {}
    for m in re.finditer(r"^var\s+(\w+)\s*:\s*([A-Za-z_][\w\[\]]*)", text, re.M):
        typed[m.group(1)] = m.group(2)
    value_types = {"String", "StringName", "int", "float", "bool", "Vector2",
                   "Vector3", "Color", "Transform3D", "Basis", "Quaternion"}
    for name, kind in typed.items():
        if kind not in value_types:
            continue
        for m in re.finditer(rf"\b{re.escape(name)}\s*==\s*null\b", text):
            line_no = text[:m.start()].count("\n") + 1
            if text[:m.start()].count("\n") and _in_comment(raw, line_no):
                continue
            msgs.append(
                f"{rel}:{line_no}: '{name}' is declared {kind}, so "
                f"`{name} == null` is never true - the guard is dead code and "
                f"whatever it was protecting against still happens")


def _in_comment(raw: str, line_no: int) -> bool:
    lines = raw.split("\n")
    if line_no > len(lines):
        return False
    body = lines[line_no - 1]
    return body.lstrip().startswith("#") or "#" in body.split("`")[-1]


def check_dead_code(path: Path, raw: str, msgs: list[str]) -> None:
    """Private variables that are never used, and signals never emitted.

    These are Godot editor warnings (UNUSED_PRIVATE_CLASS_VARIABLE,
    UNUSED_SIGNAL). They matter beyond tidiness: `signal dashed` was declared and
    connected in main.gd but never emitted, so the dash *sound* silently never
    played. A connected signal that is never emitted is a dead feature.
    """
    rel = path.relative_to(ROOT)
    body = strip_script(raw)

    # Names are matched on word boundaries so `_falling_since_y` does not count
    # as a use of `_falling_since` and vice versa.
    def uses(name: str) -> int:
        return len(re.findall(rf"(?<![\w]){re.escape(name)}(?![\w])", body))

    for line_no, line in enumerate(raw.split("\n"), 1):
        m = re.match(r"\s*(?:@export\s+)?var\s+(_[A-Za-z]\w*)\s*(?::|:?=)", line)
        if m and uses(m.group(1)) <= 1:
            msgs.append(f"{rel}:{line_no}: private variable '{m.group(1)}' is "
                        f"declared but never used")

    for m in re.finditer(r"^signal\s+([A-Za-z_]\w*)", body, re.M):
        name = m.group(1)
        line_no = body[:m.start()].count("\n") + 1
        emits_directly = re.search(
            rf"(?<![\w]){re.escape(name)}\.emit\(", body)
        emits_as_callable = re.search(
            rf"(?<![\w]){re.escape(name)}\.emit\.bind\(", body
        )
        if not emits_directly and not emits_as_callable:
            msgs.append(f"{rel}:{line_no}: signal '{name}' is declared but never "
                        f"emitted - anything connected to it is dead")
        elif not _signal_is_connected(name):
            # The mirror case, and the one that actually bit this build:
            # wave_director emitted `hound_killed` and nothing listened, so the
            # kill that is supposed to pay a soul paid nothing. A signal with no
            # listener anywhere in the project is a feature that does not exist,
            # and it looks completely correct in the file that declares it.
            msgs.append(f"{rel}:{line_no}: signal '{name}' is emitted but "
                        f"nothing in the project connects to it - whatever it "
                        f"is supposed to trigger never happens")


def check_script(path: Path, classes: dict[str, dict], by_class: dict[str, str],
                 msgs: list[str]) -> None:
    raw = path.read_text()
    text = strip_script(raw)
    rel = path.relative_to(ROOT)

    m = EXTENDS_RE.search(raw)
    base = m.group(1).strip().strip("\"'") if m else "RefCounted"
    if base.startswith("res://"):
        target = ROOT / base[len("res://"):]
        bm = CLASSNAME_RE.search(target.read_text()) if target.exists() else None
        base = bm.group(1) if bm else "RefCounted"
    elif base not in classes:
        msgs.append(f"{rel}: extends unknown class '{base}'")

    if base not in classes:
        return
    known = local_names(raw)
    for line_no, line in enumerate(text.split("\n"), 1):
        # A leading `.method(...)` continues a receiver expression opened on
        # the previous line. It is not an unqualified self-call.
        if re.match(r"^\s*\.\s*[A-Za-z_]\w*\s*\(", line):
            continue
        stripped = line.strip()
        if not stripped or stripped.startswith(("func ", "static func ")):
            # a declaration's own name is not a call; args still are, but the
            # arg check below skips nothing, so just guard the head
            pass
        # Qualified static calls: Input.is_action_just_pressed(...)
        for cls, meth in QUALIFIED_RE.findall(line):
            if cls in BUILTIN_TYPES or cls not in classes:
                continue
            if cls in by_class:      # a script class_name
                continue
            if meth == "new":
                continue
            if not has(classes, cls, "methods", meth) and \
                    meth not in classes[cls]["constants"]:
                msgs.append(f"{rel}:{line_no}: {cls}.{meth}() is not a method of {cls}")
        # Unqualified calls: could be a local func/variable or an inherited method
        for name in CALL_RE.findall(line):
            if name in NOT_METHODS or name in ANNOTATIONS or name in BUILTIN_TYPES \
                    or name in known or name in KEYWORDS:
                continue
            if name[0].isupper():
                continue  # likely a type/cast/enum constructor
            if has(classes, base, "methods", name):
                continue
            if name in GLOBAL_FUNCS or name in SCRIPT_BUILTINS:
                continue
            if name in by_class:
                continue
            msgs.append(f"{rel}:{line_no}: {name}() is not a method of {base} "
                        f"(or its ancestors)")

    # @onready node typing: does the scene node have that type?
    scene = ROOT / "scenes" / f"{path.stem}.tscn"
    if scene.exists():
        types = scene_node_types(scene)
        for line_no, line in enumerate(raw.split("\n"), 1):
            om = ONREADY_RE.match(line)
            if not om:
                continue
            _, declared, node_path = om.groups()
            base_type = declared.split("[")[0]
            if base_type in BUILTIN_TYPES or base_type not in classes:
                continue
            actual = types.get(node_path)
            if actual and actual != "instance" \
                    and actual not in chain(classes, base_type):
                msgs.append(f"{rel}:{line_no}: ${node_path} is {actual}, "
                            f"but is declared as {base_type}")


def scene_node_types(path: Path) -> dict[str, str]:
    types: dict[str, str] = {}
    stack: list[str] = []
    for head in re.findall(r"^\[node ([^\]]*)\]", path.read_text(), flags=re.M):
        nm = re.search(r'name="([^"]+)"', head)
        tp = re.search(r'type="([^"]+)"', head)
        parent = re.search(r'parent="([^"]*)"', head)
        inst = re.search(r'instance=ExtResource\("([^"]+)"\)', head)
        if not nm:
            continue
        if parent is None:
            stack = [nm.group(1)]
        else:
            base = parent.group(1)
            parts = [] if base in ("", ".") else base.split("/")
            stack = stack[:1] + parts + [nm.group(1)]
        key = "/".join(stack[1:]) if len(stack) > 1 else stack[0]
        if tp:
            types[key] = tp.group(1)
        elif inst:
            # An instanced node's type is the ROOT TYPE OF THE INSTANCED SCENE,
            # not "instance". Leaving it as "instance" made every
            # `@onready var player: Player = $Player` look wrong, because
            # "instance" is not in Player's inheritance chain - the gate was
            # reporting correct code as an error the moment it could resolve
            # project classes at all.
            types[key] = instanced_root_type(path, inst.group(1)) or "instance"
    return types


def instanced_root_type(scene: Path, ext_id: str) -> str:
    text = scene.read_text()
    m = re.search(rf'\[ext_resource type="PackedScene" path="([^"]+)" id="{ext_id}"',
                  text)
    if m is None:
        return ""
    target = ROOT / m.group(1)[len("res://"):]
    if not target.exists():
        return ""
    for head in re.findall(r"^\[node ([^\]]*)\]", target.read_text(), flags=re.M):
        if "parent=" in head:
            continue
        tp = re.search(r'type="([^"]+)"', head)
        sc = re.search(r'script=ExtResource\("([^"]+)"\)', head)
        if sc:
            sm = re.search(rf'\[ext_resource type="Script" path="([^"]+)" '
                           rf'id="{sc.group(1)}"', target.read_text())
            if sm:
                script = ROOT / sm.group(1)[len("res://"):]
                cm = CLASSNAME_RE.search(script.read_text()) if script.exists() else None
                if cm:
                    return cm.group(1)
        if tp:
            return tp.group(1)
    return ""


GLOBAL_FUNCS: set[str] = set()

# GDScript language constructs, not engine methods (and not in @GlobalScope).
# GDScript annotations are keywords, not methods (`@export_file("*.json")`).
ANNOTATIONS = {"export", "export_range", "export_enum", "export_exp_easing",
               "export_flags", "export_file", "export_dir", "export_multiline",
               "export_color_no_alpha", "export_node_path", "export_placeholder",
               "export_storage", "export_custom", "export_group", "export_subgroup",
               "export_tool_button", "export_category", "onready", "tool", "icon",
               "warning_ignore", "warning_ignore_start", "warning_ignore_restore",
               "rpc", "static_unload", "abstract"}

SCRIPT_BUILTINS = {"preload", "load", "print", "printerr", "printraw", "prints",
                   "printt", "push_error", "push_warning", "assert", "str", "int",
                   "float", "bool", "range", "len", "sign", "abs", "min", "max",
                   "type_exists", "is_instance_of", "funcref", "weakref"}


def load_globals(classes: dict[str, dict]) -> None:
    g = classes.get("@GlobalScope")
    if g:
        GLOBAL_FUNCS.update(g["methods"])


# --------------------------------------------------------------------------
# .tscn property check
# --------------------------------------------------------------------------

DECL_RE = re.compile(
    r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:static\s+)?(?:func\s+(\w+)|var\s+(\w+)|"
    r"const\s+(\w+)|signal\s+(\w+))", re.M)


def load_project_classes(classes: dict[str, dict],
                         by_class: dict[str, str]) -> None:
    """Teach the reference about THIS project's classes.

    Until a script extended another script there was nothing to resolve: every
    `extends` named an engine class in doc/classes. `Lord extends Enemy` is the
    first project-class base, and without this the gate reports "extends unknown
    class 'Enemy'" on correct code - a gate that cannot express the language is
    worse than no gate, because the next person turns it off.

    A project class is its parent's members plus its own declarations, so
    resolving it needs the parent resolved first. Three passes is enough for any
    chain this project will ever have; the loop stops as soon as it settles.
    """
    pending = dict(by_class)
    for _ in range(3):
        if not pending:
            return
        settled: list[str] = []
        for name, res in pending.items():
            text = strip_script((ROOT / res[len("res://"):]).read_text())
            m = EXTENDS_RE.search(text)
            base = m.group(1).strip().strip("\"'") if m else "RefCounted"
            if base not in classes:
                continue
            # `inherit` and `constant_values` are not sets: chain() walks
            # `inherit` up to Object, and dropping it made every member lookup
            # on a project class crash instead of resolve.
            info = {k: (set(v) if isinstance(v, set) else v)
                    for k, v in classes[base].items()}
            info["inherit"] = base
            for kind in ("methods", "members", "signals", "constants"):
                info.setdefault(kind, set())
            for dm in DECL_RE.finditer(text):
                fn, var, const, sig = dm.groups()
                if fn:
                    info["methods"].add(fn)
                elif var:
                    info["members"].add(var)
                elif const:
                    info["constants"].add(const)
                elif sig:
                    info["signals"].add(sig)
            classes[name] = info
            settled.append(name)
        for name in settled:
            del pending[name]
    for name in pending:
        print(f"  WARNING: could not resolve the parent of project class '{name}'")


def check_scenes(classes: dict[str, dict], msgs: list[str]) -> None:
    for scene in sorted((ROOT / "scenes").glob("*.tscn")):
        rel = scene.relative_to(ROOT)
        text = scene.read_text()
        for sec in re.split(r"^\[", text, flags=re.M)[1:]:
            head, _, body = sec.partition("]\n")
            hm = re.match(r'node name="([^"]+)"(?: type="([^"]+)")?(?: parent="([^"]*)")?'
                          r'(?: instance=ExtResource)', head)
            if not hm:
                continue
            name, ntype = hm.group(1), hm.group(2)
            if not ntype or ntype not in classes:
                continue
            for line in body.split("\n"):
                pm = re.match(r"^([A-Za-z0-9_/]+) = ", line)
                if not pm:
                    continue
                prop = pm.group(1)
                if prop.startswith(("metadata/", "theme_override_")) or "/" in prop:
                    continue
                if prop in ("script", "name", "unique_name_in_owner", "parent",
                            "owner", "index", "instance"):
                    continue
                if has(classes, ntype, "members", prop):
                    continue
                msgs.append(f"{rel}: {name} ({ntype}): '{prop}' is not a {ntype} member")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--docs", default=None)
    args = ap.parse_args()

    candidates = [args.docs, os.environ.get("GODOT_DOC_DIR"),
                  "/tmp/godot47/doc/classes", str(ROOT.parent / "godot/doc/classes")]
    docs = next((Path(c) for c in candidates if c and Path(c).exists()), None)
    if docs is None and COMMITTED_INDEX.exists():
        docs = COMMITTED_INDEX
    if docs is None:
        print("skip: Godot class reference not found "
              "(pass --docs /path/to/godot/doc/classes)")
        return 0

    classes = load_docs(docs)
    load_globals(classes)
    by_class = script_class_map()
    load_project_classes(classes, by_class)
    msgs: list[str] = []
    for path in sorted((ROOT / "scripts").glob("*.gd")):
        check_script(path, classes, by_class, msgs)
        check_member_access(path, path.read_text(), classes, msgs)
        check_enum_constants(path, path.read_text(), classes, msgs)
        check_shadowing(path, path.read_text(), msgs)
        check_dead_code(path, path.read_text(), msgs)
        check_null_guards(path, path.read_text(), msgs)
        check_enum_literals(path, path.read_text(), classes, by_class, msgs)
        check_enum_casts(path, path.read_text(), msgs)
    check_scenes(classes, msgs)

    if msgs:
        for m in msgs:
            print(f"  ERROR: {m}")
        print(f"\n{len(msgs)} problems found")
        return 1
    print(f"OK — scripts and scenes match the Godot class reference ({docs})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
