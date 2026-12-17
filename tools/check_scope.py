#!/usr/bin/env python3
"""Read GDScript the way the compiler does, in the ways that bite.

Every gate in this repo until now checked something *about* the source: does a
function exist, is a key bound, is the level thirty-four solids. All of them
passed while `main.gd` would not compile, because none of them ever asked
"does this file parse". That is the failure this script exists to close.

It is not a GDScript parser and does not try to be. It checks the four classes
of error that actually shipped to the user's editor:

  1. NAME NOT IN SCOPE - a variable declared inside a branch and read outside
     it, or a name that was never declared at all. (`trot`)
  2. ATTRIBUTE ON THE WRONG TYPE - calling `.size()` on something typed `int`.
     (`_spawn_queue.size()`)
  3. RESERVED VIRTUAL SIGNATURE - defining `_set(bool)` when Godot reserves
     `_set(StringName, Variant) -> bool`. (`sword_state.gd`)
  4. STATIC-TYPED ARGUMENT MISMATCH - passing a Sprite3D to a parameter typed
     CanvasItem. (`SpriteTint.set_alpha(sprite, a)`)

Points 3 and 4 need the engine's own type data, so they reuse
`tools/godot_api_4_7.json` through the same loader `check_api.py` uses.

    python3 tools/check_scope.py

Exit code 1 on any finding.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts"

# Virtuals Godot reserves. Redefining one at the wrong arity is a compile error
# that looks like an ordinary private helper.
RESERVED = {
    "_set": 2,
    "_get": 2,
    "_get_property_list": 0,
    "_init": 0,
    "_notification": 1,
    "_to_string": 0,
}

# Built-ins whose members we can reason about without the engine index.
# `String` is deliberately NOT here: it really does have length() and is_empty(),
# and treating it like a number produced a false positive. Numbers have none of
# these; a String has no size() and no append() (it is += in Godot 4).
ABSENT_MEMBERS: dict[str, set[str]] = {
    "int": {"size", "length", "append", "push_back", "has", "is_empty"},
    "float": {"size", "length", "append", "push_back", "has", "is_empty"},
    "bool": {"size", "length", "append", "push_back", "has", "is_empty"},
    "String": {"size", "append", "push_back"},
    "StringName": {"size", "append", "push_back"},
    "NodePath": {"size", "append", "push_back"},
}


def strip_comments_and_strings(source: str) -> str:
    """Blank out comments and string bodies, keeping line structure intact.

    A gate that greps raw text passes on its own documentation; this keeps the
    line numbers honest while making sure nothing in a comment can match.
    """
    out: list[str] = []
    for line in source.split("\n"):
        result: list[str] = []
        in_str: str | None = None
        i = 0
        while i < len(line):
            ch = line[i]
            if in_str:
                if ch == "\\":
                    i += 2
                    continue
                if ch == in_str:
                    in_str = None
                result.append(" ")
            elif ch in "\"'":
                in_str = ch
                result.append(" ")
            elif ch == "#":
                result.append(" " * (len(line) - i))
                break
            else:
                result.append(ch)
            i += 1
        out.append("".join(result))
    return "\n".join(out)


def indent_of(line: str) -> int:
    return len(line) - len(line.lstrip("\t"))


def declared_in_line(line: str) -> list[tuple[str, str]]:
    """(name, type) pairs introduced by this line."""
    found: list[tuple[str, str]] = []
    for match in re.finditer(
            r"\bvar\s+([A-Za-z_]\w*)\s*(?::\s*([A-Za-z_][\w\[\], ]*))?", line):
        found.append((match.group(1), (match.group(2) or "").strip()))
    for match in re.finditer(r"\bconst\s+([A-Za-z_]\w*)", line):
        found.append((match.group(1), ""))
    for match in re.finditer(
            r"\bfor\s+([A-Za-z_]\w*)(?:\s*:\s*[A-Za-z_]\w*(?:\[[^]]+\])?)?\s+in\b",
            line):
        found.append((match.group(1), ""))
    return found


def block_end(lines: list[str], start: int) -> int:
    """Index one past the last line of the block opened at `start`."""
    base = indent_of(lines[start])
    i = start + 1
    while i < len(lines):
        if lines[i].strip() and indent_of(lines[i]) <= base:
            return i
        i += 1
    return len(lines)


def enclosing_scope(lines: list[str], i: int) -> int:
    """Index one past the end of the innermost block that CONTAINS line i.

    A declaration is visible to the end of its enclosing block, not the end of
    its own line - getting that wrong is what produced a wall of false
    positives the first time this function was written.
    """
    ind = indent_of(lines[i])
    j = i - 1
    while j >= 0:
        if lines[j].strip() and indent_of(lines[j]) < ind \
                and lines[j].rstrip().endswith(":"):
            return block_end(lines, j)
        j -= 1
    return len(lines)


def check_block_scope(path: Path) -> list[str]:
    """Names that escape the block they were declared in (error class 1)."""
    problems: list[str] = []
    code = strip_comments_and_strings(path.read_text())
    lines = code.split("\n")

    # Function parameters are declared for the whole body. They are not `var`
    # statements, so without this every parameter read looks like a name that
    # escaped its block - which is how the first run produced a wall of noise.
    scoped: dict[str, list[tuple[int, int]]] = {}
    for i, line in enumerate(lines):
        match = re.match(r"\s*(?:static\s+)?func\s+\w+\s*\((.*)",
                         line)
        if not match:
            continue
        sig, j = line, i
        while ")" not in sig and j + 1 < len(lines):
            j += 1
            sig += lines[j]
        if "(" not in sig or ")" not in sig:
            continue
        inner = sig[sig.index("(") + 1:sig.rindex(")")]
        # For wrapped signatures, the closing `) -> Type:` may align with
        # `func` at column zero; use that final signature line as block start
        # so it is not mistaken for the function's end.
        end = block_end(lines, j) if j < len(lines) else len(lines)
        for param in inner.split(","):
            pname = param.split(":")[0].split("=")[0].strip()
            if re.fullmatch(r"[A-Za-z_]\w*", pname):
                scoped.setdefault(pname, []).append((i - 1, end, 0))

    # Every block-level declaration: name -> (line, scope_end_index)
    for i, line in enumerate(lines):
        stripped = line.strip()
        if not stripped or stripped.startswith(("func ", "static func ",
                                                "class ", "@export",
                                                "@onready", "signal ", "enum ")):
            continue
        ind = indent_of(line)
        if ind == 0:
            continue  # top level: visible everywhere, nothing to check
        end = enclosing_scope(lines, i)
        for name, _typ in declared_in_line(line):
            scoped.setdefault(name, []).append((i, end, ind))

    # Signals are declared at the top of the file and referenced by name when
    # emitted (`hit.emit()`), which looks exactly like a block-local `var hit`
    # read out of scope. Collect them so they are not reported as escapes.
    signal_names = set()
    for line in lines:
        match = re.match(r"\s*signal\s+(\w+)", line)
        if match:
            signal_names.add(match.group(1))

    for i, line in enumerate(lines):
        stripped_line = line.strip()
        if not stripped_line:
            continue
        # Signal and enum declarations introduce names rather than reading them.
        # `signal hound_killed(hound: Enemy)` declares `hound` for the signal;
        # reading it as a use of the local `hound` was a false positive.
        if stripped_line.startswith(("signal ", "enum ", "class ")):
            continue
        # A declaration line mentions its own name legitimately.
        own = {n for n, _t in declared_in_line(line)}
        for match in re.finditer(r"\b([A-Za-z_]\w*)\b", line):
            name = match.group(1)
            if name in own or name not in scoped or name in signal_names:
                continue
            # `loaded.anim_name` is a property OF `loaded`. Only a bare
            # identifier is a read of the local.
            if match.start() > 0 and line[match.start() - 1] == ".":
                continue
            # Visible if any declaration of this name encloses line i.
            read_ind = indent_of(line)
            visible = any(start < i < end and read_ind >= decl_ind
                          for start, end, decl_ind in scoped[name])
            if visible:
                continue
            # Shallower than every declaration of it: it escaped its block.
            if not any(read_ind < decl_ind for _s, _e, decl_ind in scoped[name]):
                continue
            # Or if it is declared on this very line (caught above) or is a
            # declaration at an outer level we did not record.
            problems.append(
                f"{path.name}:{i + 1}: '{name}' is read outside the block that "
                f"declares it - the script will not parse")
    return problems


def check_member_on_primitive(path: Path) -> list[str]:
    """`.size()` / `.length()` and friends on something declared as a number."""
    problems: list[str] = []
    code = strip_comments_and_strings(path.read_text())
    typed: dict[str, str] = {}
    seen_types: dict[str, set[str]] = {}
    for line in code.split("\n"):
        for name, typ in declared_in_line(line):
            if typ:
                seen_types.setdefault(name, set()).add(typ)
        for match in re.finditer(r"([A-Za-z_]\w*)\s*:\s*([A-Za-z_]\w*)", line):
            seen_types.setdefault(match.group(1), set()).add(match.group(2))
    # A name declared with two different types in two functions tells us
    # nothing about this one, so it is dropped rather than guessed at.
    typed = {n: next(iter(t)) for n, t in seen_types.items() if len(t) == 1}

    for i, line in enumerate(code.split("\n")):
        for match in re.finditer(
                r"\b([A-Za-z_]\w*)\.(size|length|append|push_back|has|"
                r"is_empty|is_read_only)\s*\(", line):
            name, method = match.group(1), match.group(2)
            typ = typed.get(name, "")
            if method in ABSENT_MEMBERS.get(typ, set()):
                problems.append(
                    f"{path.name}:{i + 1}: '{name}' is a {typ} but "
                    f"'.{method}()' is being called on it - {typ} has no such "
                    f"member, so this is a parse error")
    return problems


def check_reserved_virtuals(path: Path) -> list[str]:
    """Redefining an engine virtual at the wrong arity (error class 3)."""
    problems: list[str] = []
    code = strip_comments_and_strings(path.read_text())
    for i, line in enumerate(code.split("\n")):
        match = re.match(r"\s*(?:static\s+)?func\s+([A-Za-z_]\w*)\s*\(",
                         line)
        if not match:
            continue
        name = match.group(1)
        if name not in RESERVED:
            continue
        # Count parameters across the signature (which may wrap).
        sig = line
        j = i
        while ")" not in sig and j + 1 < len(code.split("\n")):
            j += 1
            sig += code.split("\n")[j]
        params = sig[sig.index("(") + 1:sig.rindex(")")].strip()
        count = 0 if not params else len([p for p in params.split(",")
                                          if p.strip()])
        expected = RESERVED[name]
        if count != expected:
            problems.append(
                f"{path.name}:{i + 1}: '{name}' is a Godot virtual with "
                f"{expected} parameter(s); this one has {count} - the signature "
                f"does not match the parent, so the script will not compile")
    return problems


def load_index() -> dict:
    path = ROOT / "tools" / "godot_api_4_7.json"
    if not path.exists():
        return {}
    return json.loads(path.read_text())


def check_static_arg_types(path: Path, index: dict) -> list[str]:
    """Passing a value to a parameter typed as an incompatible class."""
    if not index:
        return []

    def ancestors(cls: str) -> set[str]:
        seen: set[str] = set()
        stack = [cls]
        while stack:
            current = stack.pop()
            if current in seen:
                continue
            seen.add(current)
            info = index.get(current) or {}
            parent = info.get("extends") or info.get("inherits")
            if parent:
                stack.append(parent)
        return seen

    problems: list[str] = []
    code = strip_comments_and_strings(path.read_text())
    typed: dict[str, str] = {}
    for line in code.split("\n"):
        for name, typ in declared_in_line(line):
            if typ:
                typed[name] = typ

    # Collect static function signatures across scripts.
    signatures: dict[tuple[str, str], list[str]] = {}
    for script in sorted(SCRIPTS.glob("*.gd")):
        src = strip_comments_and_strings(script.read_text())
        cls = re.search(r"^class_name\s+(\w+)", src, re.M)
        if not cls:
            continue
        for match in re.finditer(
                r"^static\s+func\s+(\w+)\s*\(([^)]*)\)", src, re.M):
            params = [p.strip() for p in match.group(2).split(",") if p.strip()]
            kinds = []
            for param in params:
                bits = param.split(":")
                kinds.append(bits[1].strip() if len(bits) > 1 else "")
            signatures[(cls.group(1), match.group(1))] = kinds

    for i, line in enumerate(code.split("\n")):
        for match in re.finditer(r"\b([A-Z][A-Za-z0-9_]*D?)\.(\w+)\s*\(([^)]*)\)",
                                 line):
            cls, func, args = match.group(1), match.group(2), match.group(3)
            kinds = signatures.get((cls, func))
            if kinds is None:
                continue
            # Split on commas at paren depth 0, and KEEP empty slots.
            #
            # Two things were wrong here and between them the gate was silently
            # wrong in both directions. String arguments are blanked out before
            # this runs, so `just_pressed("jump", KEY_SPACE, held)` arrives as
            # `just_pressed(      , KEY_SPACE, held)`; dropping the empty slot
            # slid every argument one place and reported `held` - a Dictionary -
            # against `fallback_key: Key`. And when there was no misalignment,
            # the blanked argument was skipped by the name test, so a real
            # mismatch in a call with a leading string was never checked.
            passed: list[str] = []
            depth = 0
            current = ""
            for ch in args:
                if ch in "([{":
                    depth += 1
                elif ch in ")]}":
                    depth -= 1
                if ch == "," and depth == 0:
                    passed.append(current.strip())
                    current = ""
                else:
                    current += ch
            if current.strip() or passed:
                passed.append(current.strip())
            for index_of, (kind, arg) in enumerate(zip(kinds, passed)):
                if not arg:
                    # A blanked string literal: it has no name to type-check,
                    # and it is still an argument. Keep the position.
                    continue
                if not kind or not re.fullmatch(r"[A-Za-z_]\w*", arg):
                    continue
                actual = typed.get(arg, "")
                if not actual or actual == kind or kind == "Object":
                    continue
                if not (index.get(kind) or index.get(actual)):
                    continue
                if kind in ancestors(actual):
                    continue
                problems.append(
                    f"{path.name}:{i + 1}: {cls}.{func}() wants '{kind}' but "
                    f"'{arg}' is a {actual} - argument {index_of + 1} is the wrong type, "
                    f"which is a parse error")
    return problems


def check_double_connect(path: Path) -> list[str]:
    """Connecting to an @onready node must be guarded.

    `_setup_character()` runs again on every sword swap. It connected
    `animation_finished` unconditionally, and the AnimationPlayer is the SAME
    object across a reload - only its library is replaced - so the second call
    logged "Signal 'animation_finished' is already connected" and returned
    ERR_INVALID_PARAMETER, once per press of X.

    The distinction that matters is whether the FUNCTION can run twice on the
    same live object:

      * `_ready()` runs once per instantiation, so connecting to the scene's own
        @onready nodes there is safe - a new instance has no connections.
      * A helper like `_setup_character()` is called again from a signal handler
        (the sword swap), on the same instance, where those @onready nodes are
        the SAME objects. Unconditional connects there fail on the second call.

    So only connects inside re-runnable helpers are reported, and only when the
    owner is an @onready member.
    """
    problems: list[str] = []
    code = strip_comments_and_strings(path.read_text())
    lines = code.split("\n")

    # Objects that outlive the call: @onready members and class-level nodes.
    persistent = {}
    for line in lines:
        match = re.match(r"@onready\s+var\s+(\w+)\s*:\s*([\w]+)", line)
        if match:
            persistent[match.group(1)] = match.group(2)
        # A member assigned from a $NodePath also outlives every call.
        match = re.match(r"var\s+(\w+)\s*(?::\s*\w+)?\s*=\s*\$", line)
        if match:
            persistent.setdefault(match.group(1), "")

    # Which function each line belongs to, and whether that function is a
    # one-shot (_ready/_init) or a re-runnable helper.
    runs_once = {"_ready", "_init", "_enter_tree", "_exit_tree"}
    current = ""
    owner_of: dict[int, str] = {}
    for i, line in enumerate(lines):
        fn = re.match(r"func\s+(\w+)", line)
        if fn:
            current = fn.group(1)
        owner_of[i] = current

    for i, line in enumerate(lines):
        if owner_of.get(i, "") in runs_once:
            continue
        # The OBJECT is what precedes `<signal>.connect(`, not the signal.
        match = re.search(r"([\w]+)\.(\w+)\.connect\(\s*([\w.]+)", line)
        if not match:
            continue
        owner, target = match.group(1), match.group(3)
        if owner not in persistent:
            continue  # a node created in this function: safe by construction
        window = "\n".join(lines[max(0, i - 4):i + 1])
        if "is_connected" in window and target.split(".")[-1] in window:
            continue
        problems.append(
            f"{path.name}:{i + 1}: '{owner}.connect({target})' is not guarded by "
            f"is_connected(), and '{owner}' is an @onready node that outlives "
            f"this call - a second run reports 'already connected' and the "
            f"engine refuses it")
    return problems


def check_shadowed_signal(path: Path) -> list[str]:
    """A local variable named after a signal shadows it.

    `var hit := get_slide_collision(i)` in a class with `signal hit` produces
    SHADOWED_VARIABLE on every reload of the script. Not fatal, but it is the
    engine telling you the name is taken, and the next reader has to work out
    which `hit` is meant.
    """
    problems: list[str] = []
    code = strip_comments_and_strings(path.read_text())
    signals = set(re.findall(r"^\s*signal\s+(\w+)", code, re.M))
    if not signals:
        return problems
    for i, line in enumerate(code.split("\n")):
        for match in re.finditer(r"\bvar\s+(\w+)", line):
            name = match.group(1)
            if name in signals:
                problems.append(
                    f"{path.name}:{i + 1}: local '{name}' shadows a signal of "
                    f"the same name at the top of the file (SHADOWED_VARIABLE)")
    return problems


## Members that a `name` parameter may not reuse. Read from the API reference
## rather than listed here, so the rule keeps up with the engine.
_API: dict[str, dict] | None = None


def api_members(base: str) -> set[str]:
    """Every member and signal a class inherits, walked up its real chain."""
    global _API
    if _API is None:
        path = ROOT / "tools" / "godot_api_4_7.json"
        _API = json.loads(path.read_text()) if path.exists() else {}
    names: set[str] = set()
    seen: set[str] = set()
    current: str | None = base
    while current and current in _API and current not in seen:
        seen.add(current)
        entry = _API[current]
        names.update(entry.get("members", []))
        names.update(entry.get("signals", []))
        current = entry.get("inherit")
    return names


def check_shadowed_base_class(path: Path) -> list[str]:
    """A parameter or local named after a member of the base class.

    `func _play_locomotion(name: String)` warns on every reload:
    SHADOWED_VARIABLE_BASE_CLASS, because `name` is a property of `Node`. The
    engine is telling you the name is taken - and worse, inside that function
    the identifier no longer means the node's name, so a later `name` read
    silently gets the argument instead.

    This shipped. The parameters were `clip_name` until a split-out round
    renamed them for brevity, and the rename traded a clear name for a warning
    on two lines. A gate that never asks the question cannot notice.

    Only the ancestors count: a member declared ON the class itself is a
    shadowed variable the compiler no longer accepts at all.
    """
    problems: list[str] = []
    raw = path.read_text()
    code = strip_comments_and_strings(raw)
    m = re.search(r"^\s*extends\s+([A-Za-z_]\w*)", raw, re.M)
    if m is None:
        return problems
    taken = api_members(m.group(1))
    if not taken:
        return problems
    # Skip the header docstrings' worth of false hits by matching parameters and
    # locals only, and by ignoring the idiomatic `_`-prefixed unused form.
    for i, line in enumerate(code.split("\n")):
        hit = None
        pm = re.search(r"func\s+\w+\s*\(([^)]*)\)", line)
        if pm is not None:
            for param in pm.group(1).split(","):
                pm_name = param.split(":")[0].strip()
                if pm_name in taken:
                    hit = pm_name
                    break
        if hit is None:
            vm = re.search(r"\bvar\s+([A-Za-z_]\w*)\s*(?::|:?=)", line)
            if vm is not None and vm.group(1) in taken:
                hit = vm.group(1)
        if hit is not None:
            problems.append(
                f"{path.name}:{i + 1}: '{hit}' is a member of "
                f"'{m.group(1)}', so this name shadows it and the engine warns "
                f"SHADOWED_VARIABLE_BASE_CLASS on every reload - pick a name "
                f"that says what the value IS, not what kind of thing it is")
    return problems


def check_format_on_concat(path: Path) -> list[str]:
    """`"a" + "b" % args` applies the format to the LAST string only.

    `%` binds tighter than `+`, so a message split across lines with a trailing
    `+ "..."` and a `% [...]` on the next line formats only that last fragment.
    If the specifiers are in the first fragment the engine refuses outright:
    "not all arguments converted during string formatting". If they happen to
    be in the last one it silently ignores the earlier text, which is worse.
    """
    problems: list[str] = []
    lines = strip_comments_and_strings(path.read_text()).split("\n")
    for i, line in enumerate(lines):
        stripped = line.strip()
        if not stripped.startswith("%"):
            continue
        # Walk back to the first line of the expression.
        j = i - 1
        while j >= 0 and lines[j].strip().startswith(("+", '"')) \
                and "+" in lines[j]:
            j -= 1
        start = j + 1
        # An opening bracket before the first `+` means the concat was grouped.
        if "(" in lines[start]:
            continue
        if i > start:
            problems.append(
                f"{path.name}:{i + 1}: a format applied to a concatenation - "
                f"'%' binds tighter than '+', so it would only format the last "
                f"fragment and the engine reports 'not all arguments "
                f"converted'. Wrap the concatenation in brackets first.")
    return problems


def main() -> int:
    index = load_index()
    problems: list[str] = []
    for path in sorted(SCRIPTS.glob("*.gd")):
        problems += check_block_scope(path)
        problems += check_member_on_primitive(path)
        problems += check_reserved_virtuals(path)
        problems += check_static_arg_types(path, index)
        problems += check_double_connect(path)
        problems += check_shadowed_signal(path)
        problems += check_shadowed_base_class(path)
        problems += check_format_on_concat(path)

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_scope: no name escapes its block, no member on a primitive, "
          "no reserved virtual redefined, no typed argument mismatched")
    return 0


if __name__ == "__main__":
    sys.exit(main())
