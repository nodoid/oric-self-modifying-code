# Self-Modifying Code on the Oric

## Part 3 — Writing Instructions

*Part 3 of 5. Previous: [Patching Operands](../02-operands) · Next: [A Game](../04-game)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/codegen.s` | `emit_abs` and `emit_rts` write instructions into `codebuf`; `gen_copy` emits an unrolled `LDA`/`STA` pair per byte; `gen_fill` emits `LDA #value`/`STA abs` pairs; `execute` calls the buffer; `select` patches a `JMP` operand to dispatch without indirection or `JMP (abs)`; `loop_copy` is the indexed-loop baseline the generated code is measured against. |
| `tests/test_codegen.py` | Checks the emitted opcode bytes and the `RTS` position, runs 16 bytes of generated copy with a guard byte, and asserts the 32-byte benchmark — 274 cycles generated against 615 for the loop. |

```sh
make            # build/codegen.bin
make test       # run the tests and the benchmark
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. The
binary links at `$0500`.

---

Part 2 ended with a copy routine that patched its operands for every byte and
took 55 cycles per byte to do it. The fix is not to patch faster. The fix is to
write the addresses into the instruction stream once, as part of a routine that
did not exist until the program needed it.

This is code generation: the program builds machine code in a RAM buffer and then
calls it. On a 6502 it is straightforward, because instructions are just bytes and
the buffer is just memory.

---

## The idea

A byte-for-byte copy is 16 bits of information per byte: where to read, where to
write. An indexed loop keeps those 16 bits in zero page and pays for the
indirection on every iteration. A generated copy bakes them into the instruction:

```
AD 00 90      LDA $9000
8D 00 91      STA $9100
AD 01 90      LDA $9001
8D 01 91      STA $9101
...
60            RTS
```

Six bytes per copied byte, eight cycles per copied byte (four for the load, four
for the store), and no loop, no counter, no pointer, no branch. For 32 bytes that
is 274 cycles measured, against 615 for the indexed loop.

The price is the generator: 5,309 cycles to emit those 32 bytes. Total for one
run: 5,583 cycles. The loop wins for a single copy. The generated version wins
from about the sixteenth run onwards:

```
break-even runs = generator cost / (loop cost - generated cost)
                = 5309 / (615 - 274)
                = 15.6
```

That number is the whole design rule for code generation on this machine.
Generate code for routines that run every frame, every sprite, every scanline, or
every level. Do not generate code for a one-shot copy; just use the loop.

| 32-byte copy | Cycles | Per byte |
|---|---|---|
| Generated: `gen_copy` + `execute` | 5,583 (5,309 + 274) | 174 incl. generation |
| Generated, reused | 274 | 8.6 |
| Indexed loop `(zp),Y` | 615 | 19.2 |

---

## The generator

`src/codegen.s` has two emitters. `emit_abs` writes a three-byte instruction:

```asm
emit_abs:
        ldy #0
        sta (gen_ptr),y         ; opcode
        iny
        lda emit_addr
        sta (gen_ptr),y         ; low byte
        iny
        lda emit_addr+1
        sta (gen_ptr),y         ; high byte
        iny
        tya
        clc
        adc gen_ptr
        sta gen_ptr
        bcc emit_done
        inc gen_ptr+1
emit_done:
        rts
```

`gen_ptr` is the write cursor. `emit_addr` is the address the emitted
instruction will use. A byte's worth of copy is two calls:

```asm
        txa                     ; emit_addr = src + i
        clc
        adc src
        sta emit_addr
        lda src+1
        adc #0
        sta emit_addr+1
        lda #$AD                ; LDA absolute
        jsr emit_abs

        txa                     ; emit_addr = dst + i
        clc
        adc dst
        sta emit_addr
        lda dst+1
        adc #0
        sta emit_addr+1
        lda #$8D                ; STA absolute
        jsr emit_abs
```

The 16-bit arithmetic is the same low-byte-then-high-byte-with-carry pattern as
Part 2, except that the destination is `emit_addr` rather than the operand of a
live instruction. The generator is ordinary code; only its output is unusual.

`gen_fill` is the same shape with `LDA #value` instead of `LDA abs`, which is how
you generate a fast memset for a particular value and length.

The buffer is 512 bytes, enough for 64 copy pairs plus `RTS`. Six bytes per byte
is a real constraint: a generated copy of a whole 8,000-byte screen would need
48,000 bytes of code, which is why this technique is for small, hot routines and
not for bulk transfers.

---

## Calling generated code

The buffer is inside the program, in RAM, and it ends with `RTS`. So it is just a
subroutine:

```asm
execute:
        jsr codebuf
        rts
```

The first time this happens, the CPU fetches opcodes from bytes that were `.res`
zeros a moment ago. There is no cache to invalidate, no memory protection to
disable, no instruction pipeline to flush. On a 6502 this is not a trick; it is
the normal memory model.

The generated code must be position-independent in the sense that it contains
absolute addresses chosen by the generator, not labels resolved by the linker. In
practice that means the generator has to know the addresses it is baking in, and
the program has to know that the buffer is not going to move. Both are easy on a
machine with no MMU and no relocatable loader.

---

## Dispatch without indirection

The third routine, `select`, patches the operand of a `JMP`:

```asm
select:
        cmp #1
        beq sel_b
        bcs sel_c
        lda #<handler_a
        sta jmp_patch+1
        lda #>handler_a
        sta jmp_patch+2
        rts
...
call_selected:
jmp_patch:
        jmp handler_a
```

A patched `JMP abs` costs three cycles and needs no zero page. The alternatives
are a jump table (four cycles for the indirect load plus the jump, plus a pointer)
or `JMP (abs)` — which exists on the NMOS 6502 but has the famous page-boundary
bug: if the pointer sits at `$xxFF`, the high byte is fetched from `$xx00`
instead of the next page. Patching the operand avoids both.

The same trick works for `JSR`, which is how the sprite engine in Part 5 enters a
chosen row of its unrolled ladder. There is no `JSR (abs)` on the 6502, so a
patched operand is the normal way to call a computed address.

Dispatch is where self-modifying code most often pays for itself in real
programs. The patch happens once per state change, and the saving happens on
every call.

---

## Where generated code belongs in a game

Three places, in order of value:

1. **A renderer that runs every frame.** If a sprite is drawn sixty times a
   second, the 5,000-cycle generator cost disappears in two seconds.
2. **A routine whose shape depends on data.** A blitter for a 12-pixel-wide
   sprite can be generated once per sprite type; a text renderer can have one
   generated routine per character width.
3. **A one-time transformation of the screen or a level.** Generate a routine
   that clears the playfield, draw the level with it, then reuse the buffer for
   something else.

It does not belong in a one-shot copy, a level loader, or anything whose cycle
budget is already dominated by something else. The measured break-even is the
test, and it is cheap to compute before writing the generator.

There is a second, non-performance reason to generate code: it can be smaller
than the general routine. A generated 8-row sprite blitter has no height check,
no loop counter and no address arithmetic; it is just eight copies. On a machine
where the whole game has to fit under the character set at `$9800`, that matters.

---

## Testing generated code

The tests check the emitted bytes, not just the result:

```python
assert m.peek(code) == 0xAD, "first emitted instruction is LDA abs"
assert m.peek(code + 3) == 0x8D, "second emitted instruction is STA abs"
assert m.peek(code + 16 * 6) == 0x60, "RTS terminates the generated code"
```

Then they call `execute` and compare 16 bytes of output, and check that a guard
byte after the destination survived. If the generator emits an instruction with
the wrong length, the `RTS` lands in the wrong place and the test fails loudly
instead of silently corrupting memory.

The benchmark is part of the test suite too:

```
test_codegen: ok (32 bytes: generated 274 cycles = 8.6/byte, loop 615 = 19.2/byte)
```

Having the numbers in the test output means a future optimisation that makes the
generator slower — or the generated code longer — shows up immediately.

---

## Build and run

```sh
make
make test
```

`build/codegen.bin` is linked at `$0500` like the others. The demo copies a
16-byte table to `$2000`; on a real Oric that is inside the BASIC program area, so
either run it from a machine-code loader or change `$2000` to a free buffer.

---

## What is next

Part 4 puts all of this together in a game: a ball whose screen address lives
inside the instruction that draws it, a paddle and a brick wall drawn by a
patched store that walks down the screen, and a keyboard scanner that does not
use the ROM. It also contains the two performance bugs that measuring found, and
their fixes.

*Next: [Part 4 — A Game](../04-game)*
