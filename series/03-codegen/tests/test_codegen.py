#!/usr/bin/env python3
"""Headless checks for codegen.s: emit, run, dispatch, measure."""

import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
from smc6502 import Machine, load_labels  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[1]
m = Machine(ROOT / "build" / "codegen.bin",
            load_labels(ROOT / "build" / "codegen.lbl"))


def set_word(label, value):
    m.poke(m.labels[label], value & 0xFF)
    m.poke(m.labels[label] + 1, value >> 8)


# 1. gen_copy(16) emits the expected instruction stream.
src, dst = 0x9000, 0x9100
for i in range(16):
    m.poke(src + i, 0x40 + i)
m.poke(dst + 16, 0xEE)
set_word("src", src)
set_word("dst", dst)
m.poke(m.labels["len"], 16)
m.call("gen_copy")
code = m.labels["codebuf"]
assert m.peek(code) == 0xAD, "first emitted instruction is LDA abs"
assert m.peek(code + 1) == src & 0xFF
assert m.peek(code + 2) == src >> 8
assert m.peek(code + 3) == 0x8D, "second emitted instruction is STA abs"
assert m.peek(code + 6) == 0xAD, "next pair follows immediately"
assert m.peek(code + 16 * 6) == 0x60, "RTS terminates the generated code"

# 2. The generated program actually copies.
m.call("execute")
assert [m.peek(dst + i) for i in range(16)] == [0x40 + i for i in range(16)]
assert m.peek(dst + 16) == 0xEE, "guard byte untouched"

# 3. gen_fill emits LDA #imm / STA abs pairs.
set_word("dst", 0x9200)
m.poke(m.labels["len"], 8)
m.poke(m.labels["fill_value"], 0x5A)
m.call("gen_fill")
assert m.peek(m.labels["codebuf"]) == 0xA9
assert m.peek(m.labels["codebuf"] + 1) == 0x5A
m.call("execute")
assert [m.peek(0x9200 + i) for i in range(8)] == [0x5A] * 8
assert m.peek(0x9208) == 0x00, "filled exactly eight bytes"

# 4. Patched-jump dispatch picks the right handler.
for mode, value in ((0, 0xA1), (1, 0xB2), (2, 0xC3)):
    m.mpu.a = mode
    m.call("select")
    m.call("call_selected")
    assert m.peek(m.labels["src"]) == value, f"handler for mode {mode}"

# 5. Benchmark: generated unrolled copy vs (zp),y loop, 32 bytes.
for i in range(32):
    m.poke(src + i, i ^ 0x5A)
set_word("src", src)
set_word("dst", 0x9300)
m.poke(m.labels["len"], 32)
m.call("gen_copy")
gen_cycles = m.call("execute")
loop_cycles = m.call("loop_copy")
assert [m.peek(0x9300 + i) for i in range(32)] == [i ^ 0x5A for i in range(32)]
assert gen_cycles < loop_cycles, (gen_cycles, loop_cycles)
per_gen = gen_cycles / 32
per_loop = loop_cycles / 32
print(f"test_codegen: ok (32 bytes: generated {gen_cycles} cycles "
      f"= {per_gen:.1f}/byte, loop {loop_cycles} = {per_loop:.1f}/byte)")
