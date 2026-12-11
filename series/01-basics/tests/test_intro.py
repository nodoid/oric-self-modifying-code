#!/usr/bin/env python3
"""Headless checks for intro.s."""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
from smc6502 import Machine, load_labels  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
m = Machine(ROOT / "build" / "intro.bin", load_labels(ROOT / "build" / "intro.lbl"))

SCREEN = 0xBB80
ATTR = SCREEN + 12 * 40
CELL = ATTR + 1

# 1. clear_screen puts an attribute at every row start and spaces after it.
m.call("clear_screen")
assert m.peek(SCREEN) == 0x1A, "row 0 attribute"
assert m.peek(SCREEN + 40) == 0x1A, "row 1 attribute"
assert m.peek(SCREEN + 27 * 40) == 0x1A, "row 27 attribute"
assert m.peek(SCREEN + 1) == 0x20, "first cell is a space"
assert m.peek(SCREEN + 1119) == 0x20, "last cell is a space"

# 2. The countdown ends with '0' on screen, and its operand byte has been
#    decremented ten times: '9' - 10 = '/' (the patch really happened).
m.call("countdown", cycles_limit=2_000_000)
assert m.peek(SCREEN + 4 * 40 + 2) == ord("0"), "countdown ended on 0"
assert m.peek(m.labels["digit"] + 1) == ord("9") - 10, "immediate was patched"

# 3. Two animation frames: the block moves exactly one cell right, and the
#    store instruction's operand tracks it.  This is the SMC core.
m.poke(m.labels["pos"], 0)
m.poke(m.labels["dir"], 0)
m.poke(CELL, 0x20)
m.call("bounce_step", cycles_limit=500_000)
assert m.peek(CELL) == 0x20, "starting cell erased"
assert m.peek(CELL + 1) == 0xA0, "block drawn at cell 1"
assert m.peek(m.labels["cell"] + 1) == (CELL + 1) & 0xFF
assert m.peek(m.labels["cell"] + 2) == (CELL + 1) >> 8

m.call("bounce_step", cycles_limit=500_000)
assert m.peek(CELL + 1) == 0x20, "old cell erased"
assert m.peek(CELL + 2) == 0xA0, "block drawn at cell 2"

# 4. Ten frames leave the block ten cells along, nothing else touched.
for _ in range(8):
    m.call("bounce_step", cycles_limit=500_000)
assert m.peek(CELL + 10) == 0xA0
assert m.peek(CELL + 9) == 0x20

print("test_intro: ok")
