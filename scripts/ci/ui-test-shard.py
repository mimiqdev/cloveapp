#!/usr/bin/env python3
"""Discover CloveUITests methods and emit deterministic -only-testing shard arguments."""

from __future__ import annotations

import argparse
from collections import defaultdict
from pathlib import Path
import sys

SWIFT_DECL_MODIFIERS = frozenset(
    {
        "public",
        "internal",
        "package",
        "private",
        "fileprivate",
        "open",
        "static",
        "class",
        "final",
        "override",
        "dynamic",
        "nonisolated",
        "mutating",
        "nonmutating",
        "required",
        "convenience",
        "lazy",
        "weak",
        "unowned",
        "optional",
        "indirect",
    }
)

DISALLOWED_METHOD_MODIFIERS = frozenset({"private", "fileprivate", "static", "class"})
DISALLOWED_TYPE_MODIFIERS = frozenset({"private", "fileprivate"})
DEFAULT_EXCLUDED_CLASSES = ("CloveSmokeTests",)


def _scan_string(
    source: str, idx: int, hashes: int, multiline: bool
) -> tuple[int, bool]:
    n = len(source)
    hash_str = "#" * hashes
    escape_prefix = "\\" + hash_str
    closing = ('"""' if multiline else '"') + hash_str

    while idx < n:
        if source.startswith(escape_prefix, idx):
            after = idx + len(escape_prefix)
            if after < n and source[after] == "(":
                return after + 1, True
            if after < n:
                idx = after + 1
                continue
            idx += 1
            continue
        if not multiline and source[idx] == "\n":
            return idx + 1, False
        if source.startswith(closing, idx):
            return idx + len(closing), False
        idx += 1
    return idx, False


def tokenize_swift(source: str) -> list[tuple[str, str]]:
    """Tokenize Swift source, skipping comments and string contents while handling \\(...)."""
    tokens: list[tuple[str, str]] = []
    i = 0
    n = len(source)
    # Stack of (hashes, multiline, paren_depth) for active \(...) interpolations.
    interp_stack: list[tuple[int, bool, int]] = []

    while i < n:
        ch = source[i]

        if ch.isspace():
            i += 1
            continue

        if source.startswith("//", i):
            nl = source.find("\n", i + 2)
            i = n if nl == -1 else nl + 1
            continue

        if source.startswith("/*", i):
            depth = 1
            i += 2
            while i < n and depth > 0:
                if source.startswith("/*", i):
                    depth += 1
                    i += 2
                elif source.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue

        # Compiler control lines (#if / #elseif / #else / #endif) have no runtime
        # declarations or braces of their own; skip to EOL/comment so their tokens
        # do not interfere with declaration parsing.
        if ch == "#":
            j = i + 1
            while j < n and source[j] == "#":
                j += 1
            if j < n and source[j] == '"':
                hashes = j - i
                multiline = source.startswith('"""', j)
                i = j + (3 if multiline else 1)
                tokens.append(("STRING", ""))
                i, entered = _scan_string(source, i, hashes, multiline)
                if entered:
                    interp_stack.append((hashes, multiline, 1))
                continue
            if j < n and source[j] == "/":
                hashes = j - i
                closing = "/" + ("#" * hashes)
                k = j + 1
                m = k
                while m < n and source[m] in (" ", "\t"):
                    m += 1
                multiline = m < n and source[m] in ("\n", "\r")
                while k < n:
                    if not multiline and source[k] == "\n":
                        k += 1
                        break
                    if source[k] == "\\" and k + 1 < n:
                        k += 2
                        continue
                    if source.startswith(closing, k):
                        k += len(closing)
                        break
                    k += 1
                tokens.append(("REGEX", ""))
                i = k
                continue

            directive_end = i + 1
            while directive_end < n and (
                source[directive_end].isalnum() or source[directive_end] == "_"
            ):
                directive_end += 1
            directive = source[i:directive_end]
            if directive in {"#if", "#elseif", "#else", "#endif", "#warning", "#error"}:
                while i < n and source[i] != "\n":
                    if source.startswith("//", i) or source.startswith("/*", i):
                        break
                    i += 1
                continue
            tokens.append(("HASH", "#"))
            i += 1
            continue

        if ch == '"':
            multiline = source.startswith('"""', i)
            i += 3 if multiline else 1
            tokens.append(("STRING", ""))
            i, entered = _scan_string(source, i, 0, multiline)
            if entered:
                interp_stack.append((0, multiline, 1))
            continue

        if interp_stack:
            if ch == "(":
                h, m, d = interp_stack[-1]
                interp_stack[-1] = (h, m, d + 1)
                tokens.append(("PAREN_OPEN", "("))
                i += 1
                continue
            if ch == ")":
                h, m, d = interp_stack[-1]
                if d == 1:
                    interp_stack.pop()
                    tokens.append(("PAREN_CLOSE", ")"))
                    i += 1
                    i, entered = _scan_string(source, i, h, m)
                    if entered:
                        interp_stack.append((h, m, 1))
                    continue
                interp_stack[-1] = (h, m, d - 1)
                tokens.append(("PAREN_CLOSE", ")"))
                i += 1
                continue

        if source.startswith("->", i):
            tokens.append(("ARROW", "->"))
            i += 2
            continue

        single = {
            "{": "BRACE_OPEN",
            "}": "BRACE_CLOSE",
            "(": "PAREN_OPEN",
            ")": "PAREN_CLOSE",
            ":": "COLON",
            ",": "COMMA",
            ";": "SEMICOLON",
            ".": "DOT",
            "@": "AT",
        }.get(ch)
        if single is not None:
            tokens.append((single, ch))
            i += 1
            continue

        if ch == "`":
            end = source.find("`", i + 1)
            if end != -1 and end > i + 1:
                ident = source[i + 1 : end]
                if (ident[0].isalpha() or ident[0] == "_") and all(
                    c.isalnum() or c == "_" for c in ident
                ):
                    tokens.append(("BACKTICK_IDENT", ident))
                    i = end + 1
                    continue

        if ch.isalpha() or ch == "_":
            j = i + 1
            while j < n and (source[j].isalnum() or source[j] == "_"):
                j += 1
            tokens.append(("IDENT", source[i:j]))
            i = j
            continue

        tokens.append(("OTHER", ch))
        i += 1

    return tokens


def _preceding_modifiers(tokens: list[tuple[str, str]], decl_idx: int) -> set[str]:
    """Collect Swift declaration modifiers immediately preceding a declaration keyword."""
    modifiers: set[str] = set()
    k = decl_idx - 1
    while k >= 0:
        kind, value = tokens[k]
        if kind == "PAREN_CLOSE":
            depth = 1
            p = k - 1
            while p >= 0 and depth > 0:
                if tokens[p][0] == "PAREN_CLOSE":
                    depth += 1
                elif tokens[p][0] == "PAREN_OPEN":
                    depth -= 1
                p -= 1
            # `p` now sits just before the matching PAREN_OPEN.
            if (
                depth == 0
                and p >= 1
                and tokens[p][0] == "IDENT"
                and tokens[p - 1][0] == "AT"
            ):
                k = p - 2
                continue
            break
        if kind == "IDENT" and k >= 1 and tokens[k - 1][0] == "AT":
            k -= 2
            continue
        if kind == "IDENT" and value in SWIFT_DECL_MODIFIERS:
            modifiers.add(value)
            k -= 1
            continue
        break
    return modifiers


def _is_ident(token: tuple[str, str]) -> bool:
    return token[0] in ("IDENT", "BACKTICK_IDENT")


def _extract_class_bases(
    tokens: list[tuple[str, str]],
) -> dict[str, set[str]]:
    """Collect top-level non-private class inheritance relationships from one file."""
    class_bases: dict[str, set[str]] = defaultdict(set)
    brace_depth = 0
    i = 0
    n = len(tokens)

    while i < n:
        kind, value = tokens[i]
        if kind == "BRACE_OPEN":
            brace_depth += 1
            i += 1
            continue
        if kind == "BRACE_CLOSE":
            brace_depth = max(0, brace_depth - 1)
            i += 1
            continue

        if brace_depth == 0 and kind == "IDENT" and value == "class":
            modifiers = _preceding_modifiers(tokens, i)
            if i + 1 < n and _is_ident(tokens[i + 1]):
                cls_name = tokens[i + 1][1]
                j = i + 2
                angle_depth = 0
                paren_depth = 0
                seen_colon = False
                in_where = False
                current_segment: list[str] = []

                def flush_segment() -> None:
                    if current_segment:
                        # Handle module-qualified names like XCTest.XCTestCase.
                        class_bases[cls_name].add(current_segment[-1])
                    current_segment.clear()

                while j < n:
                    tk, tv = tokens[j]
                    if tk == "BRACE_OPEN" and paren_depth == 0:
                        flush_segment()
                        break
                    if tk == "PAREN_OPEN":
                        paren_depth += 1
                    elif tk == "PAREN_CLOSE":
                        paren_depth = max(0, paren_depth - 1)
                    elif tk == "OTHER" and tv == "<":
                        angle_depth += 1
                    elif tk == "OTHER" and tv == ">":
                        angle_depth = max(0, angle_depth - 1)
                    elif paren_depth == 0 and angle_depth == 0:
                        if tk == "COLON" and not seen_colon:
                            seen_colon = True
                        elif seen_colon and not in_where:
                            if tk == "IDENT" and tv == "where":
                                flush_segment()
                                in_where = True
                            elif tk == "COMMA":
                                flush_segment()
                            elif _is_ident((tk, tv)):
                                current_segment.append(tv)
                    j += 1

                if modifiers & DISALLOWED_TYPE_MODIFIERS:
                    class_bases.pop(cls_name, None)
                else:
                    class_bases.setdefault(cls_name, set())

                i = j
                continue

        i += 1

    return class_bases


def _extract_class_methods(
    tokens: list[tuple[str, str]], test_classes: set[str]
) -> list[tuple[str, str]]:
    """Extract XCTest method names (Class, method) from test_classes and their extensions."""
    discovered: list[tuple[str, str]] = []
    brace_depth = 0
    active_class: str | None = None
    class_body_depth: int | None = None
    i = 0
    n = len(tokens)

    while i < n:
        kind, value = tokens[i]

        if brace_depth == 0 and kind == "IDENT" and value in ("class", "extension"):
            modifiers = _preceding_modifiers(tokens, i)
            j = i + 1
            type_name: str | None = None
            while j < n and _is_ident(tokens[j]):
                type_name = tokens[j][1]
                j += 1
                if j < n and tokens[j][0] == "DOT":
                    j += 1
                    continue
                break

            paren_depth = 0
            while j < n:
                tk = tokens[j][0]
                if tk == "PAREN_OPEN":
                    paren_depth += 1
                elif tk == "PAREN_CLOSE":
                    paren_depth = max(0, paren_depth - 1)
                elif tk == "BRACE_OPEN" and paren_depth == 0:
                    break
                j += 1

            if j < n and tokens[j][0] == "BRACE_OPEN":
                brace_depth = 1
                if (
                    type_name in test_classes
                    and not (modifiers & DISALLOWED_TYPE_MODIFIERS)
                ):
                    active_class = type_name
                    class_body_depth = 1
                else:
                    active_class = None
                    class_body_depth = None
                i = j + 1
                continue

        if kind == "BRACE_OPEN":
            brace_depth += 1
            i += 1
            continue

        if kind == "BRACE_CLOSE":
            brace_depth = max(0, brace_depth - 1)
            if brace_depth == 0:
                active_class = None
                class_body_depth = None
            i += 1
            continue

        if (
            active_class is not None
            and brace_depth == class_body_depth
            and kind == "IDENT"
            and value == "func"
        ):
            modifiers = _preceding_modifiers(tokens, i)
            if (
                not (modifiers & DISALLOWED_METHOD_MODIFIERS)
                and i + 3 < n
                and _is_ident(tokens[i + 1])
                and tokens[i + 1][1].startswith("test")
                and tokens[i + 2][0] == "PAREN_OPEN"
                and tokens[i + 3][0] == "PAREN_CLOSE"
            ):
                method_name = tokens[i + 1][1]
                k = i + 4
                has_return_arrow = False
                found_body = False
                while k < n:
                    tk = tokens[k][0]
                    if tk == "ARROW":
                        has_return_arrow = True
                        break
                    if tk in ("SEMICOLON", "BRACE_CLOSE"):
                        break
                    if tk == "BRACE_OPEN":
                        found_body = True
                        break
                    k += 1
                if found_body and not has_return_arrow:
                    discovered.append((active_class, method_name))

        i += 1

    return discovered


def discover_ui_tests(
    tests_dir: Path, excluded_classes: frozenset[str] | set[str]
) -> list[tuple[str, str]]:
    """Return sorted unique (class_name, method_name) pairs for XCTestCase methods."""
    if not tests_dir.is_dir():
        raise FileNotFoundError(f"Tests directory does not exist: {tests_dir}")

    swift_files = sorted(tests_dir.rglob("*.swift"))
    tokenized_files = [
        tokenize_swift(path.read_text(encoding="utf-8")) for path in swift_files
    ]

    all_bases: dict[str, set[str]] = defaultdict(set)
    for tokens in tokenized_files:
        for cls_name, bases in _extract_class_bases(tokens).items():
            all_bases[cls_name].update(bases)

    test_classes: set[str] = set()
    frontier = {"XCTestCase"}
    while frontier:
        next_frontier: set[str] = set()
        for cls_name, bases in all_bases.items():
            if cls_name not in test_classes and (bases & frontier):
                test_classes.add(cls_name)
                next_frontier.add(cls_name)
        frontier = next_frontier

    eligible_classes = test_classes - set(excluded_classes)
    methods: set[tuple[str, str]] = set()
    for tokens in tokenized_files:
        methods.update(_extract_class_methods(tokens, eligible_classes))

    return sorted(methods)


def select_shard(
    items: list[tuple[str, str]], shard: int, total: int
) -> list[tuple[str, str]]:
    """Return round-robin shard `shard` (1-based) of `total` shards."""
    if total < 1:
        raise ValueError(f"--total must be at least 1, got {total}")
    if shard < 1 or shard > total:
        raise ValueError(f"--shard must be between 1 and {total}, got {shard}")
    return [item for idx, item in enumerate(items) if idx % total == shard - 1]


def format_only_testing(
    target: str, tests: list[tuple[str, str]]
) -> list[str]:
    return [f"-only-testing:{target}/{cls_name}/{method}" for cls_name, method in tests]


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Emit deterministic -only-testing arguments for one CI UI test shard."
    )
    parser.add_argument(
        "--shard",
        type=int,
        required=True,
        help="1-based shard index (1..total)",
    )
    parser.add_argument(
        "--total",
        type=int,
        default=4,
        help="Total number of shards (default: 4)",
    )
    parser.add_argument(
        "--tests-dir",
        type=Path,
        default=Path("CloveUITests"),
        help="Directory containing UI test Swift files (default: CloveUITests)",
    )
    parser.add_argument(
        "--target",
        default="CloveUITests",
        help="Xcode test target name (default: CloveUITests)",
    )
    parser.add_argument(
        "--exclude-class",
        action="append",
        dest="excluded_classes",
        default=None,
        help="Test class to exclude (repeatable; default: CloveSmokeTests)",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    excluded = (
        DEFAULT_EXCLUDED_CLASSES
        if args.excluded_classes is None
        else tuple(args.excluded_classes)
    )
    try:
        all_tests = discover_ui_tests(args.tests_dir, set(excluded))
        if not all_tests:
            raise RuntimeError(f"No UI test methods found under {args.tests_dir}")
        shard_tests = select_shard(all_tests, args.shard, args.total)
        if not shard_tests:
            raise RuntimeError(
                f"No tests assigned to shard {args.shard}/{args.total} "
                f"(only {len(all_tests)} discovered)"
            )
    except (FileNotFoundError, RuntimeError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    for flag in format_only_testing(args.target, shard_tests):
        print(flag)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
