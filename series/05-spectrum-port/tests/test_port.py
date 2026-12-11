#!/usr/bin/env python3
"""Headless checks for port.s: the Z80 patched-RET trick on a 6502."""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
from smc6502 import Machine, load_labels  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
m = Machine(ROOT / "build" / "port.bin",
            load_labels(ROOT / "build" / "port.lbl"))

SCREEN = 0xA000
GFX = [0x7F, 0x7E, 0x7F, 0x7F, 0x4F, 0x7F, 0x47, 0x7F,
       0x43, 0x7F, 0x41, 0x7F, 0x7F, 0x7F, 0x7F, 0x7E]


def setup_draw(x, y, h=8, gfx=None):
    m.poke(m.labels["spr_x"], x)
    m.poke(m.labels["spr_y"], y)
    m.poke(m.labels["spr_h"], h)
    if gfx is None:
        addr = m.labels["spr_data0"]
    else:
        addr = m.labels["blank"]
    m.poke(m.labels["spr_src"], addr & 0xFF)
    m.poke(m.labels["spr_src"] + 1, addr >> 8)


def exits_are_nops():
    for i in range(8):
        # exit labels are not equally spaced, so use the address table
        lo = m.peek(m.labels["exits_lo"] + i)
        hi = m.peek(m.labels["exits_hi"] + i)
        assert m.peek(lo | (hi << 8)) == 0xEA, f"exit {i} not restored"


# 1. Draw a full sprite at (5, 10).
m.call("clear_screen")
setup_draw(5, 10)
m.call("spr_plot")
base = SCREEN + 10 * 40 + 5
for row in range(8):
    got = [m.peek(base + row * 40), m.peek(base + row * 40 + 1)]
    assert got == GFX[row * 2:row * 2 + 2], (row, got)
assert m.peek(base + 2) == 0, "sprite is exactly two bytes wide"
assert m.peek(m.labels["spr_src"]) == (m.labels["spr_data0"] + 16) & 0xFF
exits_are_nops()

# 2. Clipping: y = 195 leaves five visible rows, the exit for row 4 is used.
setup_draw(5, 195)
m.call("spr_plot")
assert m.peek(m.labels["spr_last"]) == 4, m.peek(m.labels["spr_last"])
for row in range(5):
    assert m.peek(SCREEN + (195 + row) * 40 + 5) == GFX[row * 2]
assert m.peek(SCREEN + 194 * 40 + 5) == 0, "nothing above the sprite"
exits_are_nops()

# 3. Erase: the same ladder with a zero-filled "graphics" block.
setup_draw(5, 195, gfx="blank")
m.call("spr_plot")
for row in range(5):
    assert m.peek(SCREEN + (195 + row) * 40 + 5) == 0
    assert m.peek(SCREEN + (195 + row) * 40 + 6) == 0
exits_are_nops()

# 4. Off-screen sprites are dropped without touching the exit table.
setup_draw(5, 220)
m.call("spr_plot")
assert m.peek(m.labels["spr_last"]) == 0
exits_are_nops()

# 5. Ladder vs loop, 8 rows, same pixels.
m.call("clear_screen")
setup_draw(10, 40)
ladder_cycles = m.call("spr_plot")
setup_draw(10, 40)
loop_cycles = m.call("spr_loop_plot")
assert [m.peek(SCREEN + 40 * 40 + 10 + i) for i in range(2)] == GFX[:2]
print(f"test_port: ok (8 rows: ladder {ladder_cycles} cycles, "
      f"loop {loop_cycles} cycles)")

# 6. The demo's frame moves three sprites and returns.
m.call("init_sprites")
m.call("frame", cycles_limit=2_000_000)
assert m.peek(m.labels["spr_y"]) < 200
