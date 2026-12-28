#!/usr/bin/env python3
"""Read-only JSON syntax preflight for explicitly supplied story-event drafts."""

import argparse
import json
from pathlib import Path
import sys

MAX_BYTES = 4 * 1024 * 1024


class _ObjectPairs(list):
    """Preserve duplicate raw members until we can report their complete path."""


class _NonJSONConstant:
    def __init__(self, token):
        self.token = token


def _pointer_child(parent, token):
    return f"{parent}/{str(token).replace('~', '~0').replace('/', '~1')}"


def _check_members(value, path=""):
    # JSON pointer tokens include indices for nested arrays. JSON-quote the
    # pointer in diagnostics to escape control characters in invalid member names.
    if isinstance(value, _NonJSONConstant):
        raise ValueError(f"non-JSON constant {value.token} at pointer {json.dumps(path)}")
    if isinstance(value, _ObjectPairs):
        seen = set()
        for key, _ in value:
            child = _pointer_child(path, key)
            if key in seen:
                raise ValueError(f"duplicate object member at pointer {json.dumps(child)}")
            seen.add(key)
        for key, child in value:
            _check_members(child, _pointer_child(path, key))
    elif isinstance(value, list):
        for index, child in enumerate(value):
            _check_members(child, _pointer_child(path, index))


def validate_file(path):
    """Raise ValueError for an invalid or too-large file; never write it."""
    with path.open("rb") as handle:
        raw = handle.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES:
        raise ValueError(f"input exceeds {MAX_BYTES} bytes")
    try:
        source = raw.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise ValueError(f"invalid UTF-8 at byte {exc.start}") from exc
    try:
        # No numeric conversion is needed: this checks JSON syntax and member
        # uniqueness only. Keep arbitrary finite number tokens as strings.
        value = json.loads(
            source,
            object_pairs_hook=_ObjectPairs,
            parse_constant=_NonJSONConstant,
            parse_int=str,
            parse_float=str,
        )
        _check_members(value)
    except RecursionError as exc:
        raise ValueError("JSON nesting exceeds parser limit") from exc


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", type=Path, nargs="+", help="UTF-8 JSON story-event draft(s)")
    args = parser.parse_args(argv)
    failed = False
    for path in args.files:
        try:
            validate_file(path)
        except (OSError, ValueError) as exc:
            print(f"{path}: {exc}", file=sys.stderr)
            failed = True
        else:
            print(f"{path}: STORY_EVENT_JSON_VALID")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
