# Self-Modifying Code on the Oric

## Part 2 — Patching Operands

*Part 2 of 5. Previous: [The 1 MHz Advantage](../01-basics) · Next: [Writing Instructions](../03-codegen)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/operands.s` | Three routines built on one idea. `draw_vline` draws a HIRES vertical line whose store address is patched row by row; `copy_block` moves 16 bytes through two patched operands with no zero-page pointer; `delay_patch` uses a patched immediate as its loop counter. |
| `tests/test_operands.py` | Draws a four-row line at (5, 2), checks the four bytes and the untouched byte after them, copies 16 bytes into a buffer with a guard byte, and measures the delay at 8 passes and at 1. |

```sh
make            # build/operands.bin
make test       # run the tests
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. The
binary links at `$0500`.

---

Part 1 patched an immediate and an absolute address to move a block of text
around. This part turns the address patch into something you can build a renderer
from, and — just as importantly — works out when it is actually worth doing.

The short version: patching an operand is not automatically faster than using an
indexed or indirect addressing mode. On a 1 MHz 6502, the addressing mode you
replace is often cheaper than the patch you add. Self-modifying code wins when the
patch is amortised over several uses, when it removes a zero-page pointer you
cannot spare, or when it removes control flow rather than addressing. This
article measures all three cases.

---

## The cost model

Standard NMOS 6502 timings, in cycles. One cycle is one microsecond on the Oric,
and a PAL frame is 20,000 cycles.

| Instruction | Cycles |
|---|---|
| `LDA #imm` | 2 |
| `LDA zp` | 3 |
| `LDA abs` | 4 |
| `LDA abs,X` | 4 (+1 if the index crosses a page) |
| `LDA (zp),Y` | 5 (+1 if the index crosses a page) |
| `STA abs` | 4 |
| `STA (zp),Y` | 6 |
| `INC abs` | 6 |
| `JMP abs` | 3 |
| `JSR` / `RTS` | 6 / 6 |
| `DEX` / `BNE` taken | 2 / 3 |

The pattern is clear. `LDA abs` and `STA abs` are the cheapest way to reach a
computed address, at four cycles each. The indirect modes cost one or two cycles
more per access plus the cycles needed to maintain the zero-page pointer. A
patched absolute address avoids both, at the price of patching — one `STA abs`
(four cycles) plus a carry fix-up if the low byte wraps.

So patching is worthwhile if the same address is used at least twice, or if it
replaces pointer maintenance that would otherwise cost more than the patch. It is
a loss if you patch for every single access.

That sounds obvious. It is also the mistake almost everyone makes first, and one
of the routines below makes it deliberately so that the measurement can show it.

---

## A 16-bit operand is two bytes

The mechanics are always the same. For an instruction at `label`:

```
label+0   opcode
label+1   address low byte
label+2   address high byte
```

Adding to the address:

```asm
        lda cell+1
        clc
        adc #40
        sta cell+1
        bcc no_carry
        inc cell+2
no_carry:
```

Subtracting:

```asm
        lda cell+1
        sec
        sbc #40
        sta cell+1
        bcs no_borrow
        dec cell+2
no_borrow:
```

Both are about 15 cycles. If you are advancing a screen address by one row, that
is 15 cycles per row, which is not free. Compare it with `STA (ptr),Y` at six
cycles and a zero-page pointer increment at about ten: the indirect version is
slightly cheaper. The patched version wins only if you also needed the zero-page
bytes for something else, or if the address is used more than once before it
changes.

There is one more advantage that never shows up in cycle tables: the patched
instruction needs no registers. `LDA (ptr),Y` needs a two-byte pointer and Y.
`LDA abs` needs nothing. On a machine with 256 bytes of zero page shared with the
ROM and a game that wants every register for its own state, that can be the
deciding factor.

---

## Drawing a vertical line in HIRES

`src/operands.s` contains three routines. The first is `draw_vline`, which draws
a vertical line of `vlen` bytes at column `vx`, starting at row `vy`.

The setup computes `$A000 + vy*40 + vx` and writes it into the operand of the
store:

```asm
        lda #0                  ; vline_store = SCREEN + vy*40 + vx
        ldx #0                  ; X = high byte of vy*40
        ldy vy                  ; Y = rows still to add
        beq offset_done
mul40:
        clc
        adc #40
        bcc no_carry
        inx
no_carry:
        dey
        bne mul40
offset_done:
        clc
        adc #<SCREEN
        sta vline_store+1
        txa
        adc #>SCREEN
        sta vline_store+2
        lda vline_store+1       ; add the column to the patched address
        clc
        adc vx
        sta vline_store+1
        bcc vl_start
        inc vline_store+2
```

That multiply is deliberately the naive one: add 40, `vy` times. It is easy to
read, and it is O(vy) — about 1,800 wasted cycles at the bottom of the screen. Part
4 replaces it with a fixed-cost shift, and the difference is large enough to
matter in a game loop.

The loop itself is the point:

```asm
vl_loop:
        lda #PIXEL
vline_store:
        sta SCREEN              ; the operand is the live screen address
        lda vline_store+1       ; operand += 40
        clc
        adc #ROW_BYTES
        sta vline_store+1
        bcc vl_next
        inc vline_store+2
vl_next:
        dey
        bne vl_loop
        rts
```

Measured in the py65 harness: **1,239 cycles for a 40-row line**, including the
O(vy) setup at row 10. That is about 31 cycles per row. A pointer-based version
would be in the same neighbourhood; the win here is that the routine uses no
zero-page pointer at all.

Where this really earns its keep is when the same address is used for several
stores before advancing — a sprite column with two or three bytes per row, a
masked draw that reads and writes the same address, or a fill that writes a row
of adjacent bytes. Then the patch is paid once for several four-cycle accesses.

---

## Copying a block with two patched operands

`copy_block` patches both the source of an `LDA abs` and the destination of an
`STA abs`, then copies `len` bytes:

```asm
copy_block:
        lda src
        sta copy_load+1
        lda src+1
        sta copy_load+2
        lda dst
        sta copy_store+1
        lda dst+1
        sta copy_store+2
        ...
cb_loop:
copy_load:
        lda $FFFF               ; operands patched above
copy_store:
        sta $FFFF
        jsr bump_load
        jsr bump_store
        dex
        bne cb_loop
```

This routine is here to be measured and found wanting. **64 bytes take 3,558
cycles, or 55 cycles per byte.** The indexed alternative in Part 3 does the same
job in 19.2 cycles per byte. The patching costs more than the indirect addressing
it replaces, because every byte pays for two 16-bit bumps plus two `JSR`/`RTS`
pairs.

The lesson is not "never do this". It is "do not patch per access". Part 3 fixes
the routine properly by generating unrolled code with the addresses baked in,
which drops it to 8.6 cycles per byte. Part 5 uses patched *control flow* instead
of patched data addresses, because the 6502's indexed modes are good enough for
data.

There is one legitimate use for a per-byte patch: when the two addresses are
interleaved in a way no index register can express, such as copying between two
streams with different strides. Even then, unrolling to amortise the patch is
usually better.

---

## A delay whose length is in its operand

The third routine is the simplest and the most obviously useful:

```asm
delay_patch:
delay_count:
        ldy #8                  ; delay_count+1 is the hot byte
dp_outer:
        ldx #0
dp_inner:
        dex
        bne dp_inner
        dey
        bne dp_outer
        rts
```

Measured: **10,295 cycles with the default 8 passes, 1,293 with 1 pass**. One
pass is 256 iterations of `DEX`/`BNE`, which is 1,280 cycles plus overhead, so the
measurement is exactly what the cycle table predicts.

The value of this version is that changing the delay is a single byte write, and
the byte lives inside the instruction stream rather than in a variable. A music
player can keep several of these, one per voice, and patch each one's operand
without allocating counter variables or branching on a count.

That is the honest summary of this article: the technique is cheap in registers
and expensive in cycles, so use it where registers are the scarce resource, or
where the address is reused before it changes.

---

## Bugs that the tests caught

Three mistakes in the first drafts are worth recording, because they are the
mistakes this technique produces.

**Patching the opcode instead of the operand.** `sta cell` writes to the address
of the instruction, not to its operand. The program then executes a store whose
opcode has become a screen address. It took a disassembly to see it; the test
that checked the operand bytes caught it immediately.

**Patching before moving.** The first `advance` computed `BOUNCE_MIN + pos`, then
incremented `pos`. The block therefore drew at its old position and never moved.
The fix is to move first, then compute and patch.

**Clobbering the loop counter.** `countdown` used X, `delay` used X, and the
countdown never terminated. The fix was a zero-page counter. Any routine that
calls another routine must assume A, X, Y and the flags are gone.

A fourth, more subtle bug is in `draw_vline`'s setup and is left in on purpose:
the naive multiply. It is correct, it is readable, and it is the reason Parts 4
and 5 use a different one.

---

## Building and testing

```sh
make
make test
```

The test draws a four-row line at (5, 2) and checks the four bytes, the untouched
byte after them, and that the patched operand finished at the right address. It
copies 16 bytes into a buffer with a guard byte, checks the guard survived, and
measures the patched delay with 8 passes and with 1.

Output:

```
test_operands: ok (delay 8 passes = 10295 cycles, 1 pass = 1293)
```

---

## What is next

The copy routine above is slow because it patches for every byte. The fix is not
a better patch; it is to stop patching at run time altogether. Part 3 writes the
addresses into new instructions, once, and runs the result.

*Next: [Part 3 — Writing Instructions](../03-codegen)*
