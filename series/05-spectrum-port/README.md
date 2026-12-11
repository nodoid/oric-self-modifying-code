# Self-Modifying Code on the Oric

## Part 5 — Porting from the Spectrum

*Part 5 of 5. Previous: [A Game](../04-game)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/port.s` | The 6502 port: `ladder` and its eight exits, `draw_row`, `spr_draw` (patch an exit to `RTS`, `JSR` into the ladder, restore the `NOP`), the conventional loop `spr_loop_plot` it is measured against, `mul40`, and a three-sprite HIRES demo in `frame` / `init_sprites`. |
| `z80/spr.asm` | The Z80 reference listing the port was made from. |
| `tests/test_port.py` | Draws the same sprite both ways, checks the pixels, the clipping row and the off-screen case, checks that all eight exits are restored to `NOP`, and compares the cycle counts. |

```sh
make            # build/port.bin
make test       # run the tests and the cycle comparison
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. The
binary links at `$0500`.

---

The ZX Spectrum and the Oric have a lot in common. Both are 8-bit home computers
from 1982 to 1984, both have 48K of RAM in their most common configuration, both
put the screen in the same memory as the program, and both have a 50 Hz PAL
frame.
They are also completely different machines to write a sprite routine for.

The Spectrum runs a Z80 at 3.5 MHz with a screen laid out in three 2,048-byte
thirds, each of which is split into eight character rows of 32 bytes. The Oric
runs a 6502 at 1 MHz with a screen that is simply 200 rows of 40 bytes starting
at `$A000`. The Spectrum has `LDI`, `LDIR`, 16-bit registers, `EX (SP),HL` and
`JP (HL)`. The Oric has two index registers, a 256-byte stack and 20,000 cycles
per frame.

This article ports a real, documented piece of Spectrum self-modifying code to the
Oric, and is honest about which parts survive the trip.

The original is the sprite routine described by Old Machinery in
[“ZX Sprites”](http://oldmachinery.blogspot.com/2014/04/zx-sprites.html) (2014).
A reference excerpt is in [`z80/spr.asm`](z80/spr.asm).

---

## The Spectrum routine

The problem it solves: a 16-row masked sprite has to be drawn at an arbitrary
vertical position, on a screen where rows are not contiguous. Computing the
address of every row at run time is expensive, and a loop with a row counter and
a set of boundary checks is expensive too.

The solution is a ladder. The code that draws one sprite row is repeated for
every row of the sprite. Each copy has an entry label and is followed by a byte
that is normally `NOP`:

```asm
ENTRY0:
        ; draw one row: three masked bytes
        ...
EXIT0:
        nop                     ; overwritten with RET to end here
        ; adjust the address for the next pixel row
ENTRY1:
        ...
```

To draw a sprite clipped to `n` rows, the program writes `RET` (`$C9`) over
`EXITn`, loads `HL` with `ENTRYn`, and does `JP (HL)`. The routine draws from row
`n` to the bottom of the ladder and returns. Afterwards the caller writes `NOP`
(`$00`) back.

No counter, no branch, no per-row height check. The clipping is encoded in the
return path, which is the one thing a CPU cannot cache or predict. It is a
beautifully nasty piece of code, and it is exactly the kind of thing that was
normal in Spectrum games.

---

## What survives the translation

| Spectrum | Oric | Notes |
|---|---|---|
| `RET` `$C9`, `NOP` `$00` | `RTS` `$60`, `NOP` `$EA` | Identical idea, different bytes. |
| `JP (HL)` | patched `JMP abs`, or `JMP entry0` | There is no `JMP (HL)`; patching the operand of a three-byte jump is cheaper than an indirect jump anyway. |
| `CALL nn` with a patched operand | `JSR nn` with a patched operand | There is no `JSR (abs)` on the 6502. |
| `LD (nn),A` for patching | `STA abs` over the operand bytes | Same three-byte instruction shape. |
| `POP HL` from an address table | two `LDA abs,X` loads | No 16-bit pop on the 6502. This is the biggest loss. |
| `LDI` (copy `(HL)` to `(DE)`, increment both) | `LDA (zp),Y` / `STA (zp),Y` / `INY` | The 6502 needs two pointers and an index. |
| Screen thirds, character rows, `RES 7,D` | nothing | The Oric screen is linear. This is the biggest gain. |
| Masked 3-byte rows | 2-byte rows, masking optional | See below. |

Two of these deserve more than a table row.

**The linear screen deletes most of the routine.** The Spectrum version has
separate code for crossing a character-row boundary and another for crossing a
screen third, because the address arithmetic changes at those points. The Oric
version does not: every row is `+40`, always, for all 200 rows. The port keeps the
ladder and throws away the address juggling, which is more than half of the
original.

**Masking is a different problem on the Oric.** The Spectrum routine interleaves
a mask byte and a graphics byte on the stack, then does
`AND (HL)` / `OR graphics`. The Oric's six-pixel bytes make the same trick
possible but not free: a byte covers six pixels, so a mask is a 6-bit mask and the
sprite has to be pre-shifted into one of six horizontal positions. This port
draws a byte-aligned, unmasked sprite so that the control-flow technique is the
only thing being demonstrated. Masking is an exercise for the reader with a
straightforward answer: keep two tables per sprite, one of masks and one of
graphics, and read the screen byte between the `AND` and the `ORA`.

---

## The port

`src/port.s` implements a 12×8 sprite (two bytes per row) with the ladder and the
patched exit. The row body is a macro, because a `JSR`/`RTS` pair per row costs
more than the loop counter the technique removes:

```asm
.macro SPR_ROW
        ldy #0
        lda (spr_src),y
        sta (scr),y
        iny
        lda (spr_src),y
        sta (scr),y
        lda spr_src
        clc
        adc #SPR_W
        sta spr_src
        bcc no_src_carry
        inc spr_src+1
no_src_carry:
        lda scr
        clc
        adc #40
        sta scr
        bcc no_scr_carry
        inc scr+1
no_scr_carry:
.endmacro

ladder:
entry0:
        SPR_ROW
exit0:  nop
        SPR_ROW
exit1:  nop
        ...
```

The exits are patched through two tables, `exits_lo` and `exits_hi`, because the
exits are not evenly spaced:

```asm
exits_lo:
        .byte <exit0, <exit1, <exit2, <exit3, <exit4, <exit5, <exit6, <exit7
exits_hi:
        .byte >exit0, >exit1, >exit2, >exit3, >exit4, >exit5, >exit6, >exit7
```

`spr_draw` clips, patches the chosen exit to `RTS`, computes the screen address,
and jumps into the ladder:

```asm
sd_use_it:
        sta spr_last

        tay                     ; patch exit[last] to RTS
        lda exits_lo,y
        sta patch_ptr
        lda exits_hi,y
        sta patch_ptr+1
        ldy #0
        lda #$60                ; RTS
        sta (patch_ptr),y
        ...
sd_go:
        jmp entry0              ; the pending return address is spr_plot's
```

The `JMP` matters. `spr_plot` calls `spr_draw` with `JSR`; `spr_draw` then jumps,
not calls, into the ladder, so the only return address on the stack is the one
that belongs to `spr_plot`. The patched `RTS` at the chosen exit returns straight
there. That is the 6502 equivalent of the Z80's `JP (HL)` with a `RET` waiting at
the bottom.

`spr_plot` restores the exit afterwards:

```asm
spr_plot:
        jsr spr_draw
        ldy spr_last
        lda exits_lo,y
        sta patch_ptr
        lda exits_hi,y
        sta patch_ptr+1
        ldy #0
        lda #$EA                ; NOP
        sta (patch_ptr),y
        rts
```

The patch/restore pair costs about 100 cycles per sprite. That is the price of
not having the ladder permanently modified, and it is small compared with the
cost of drawing.

---

## Measured

The test suite draws the same sprite twice, once through the patched ladder and
once through a conventional loop, and measures both with py65:

| Case | Ladder | Loop |
|---|---|---|
| 8 rows, y = 10 | **670** | 792 |
| 8 rows, y = 40 | **670** | 792 |
| 5 rows (clipped, y = 195) | **502** | 514 |

The ladder is 15% faster on a full sprite and about 2% faster when clipped. That
is a much smaller win than the Spectrum version enjoys, and it is worth
understanding why.

The Spectrum routine saves an address computation per row. Its screen layout makes
each row's address expensive to derive, so eliminating the per-row logic is a big
deal. The Oric's row step is a 16-bit `+40`, which is about 15 cycles, and the
6502's indexed modes are cheap. There is simply less to save.

The ladder still wins, for three reasons that are not in the cycle table:

1. **No row counter and no height checks.** The clipping decision is made once,
   before the draw, not per row.
2. **Variable-height sprites are free.** Change `spr_h` and the same ladder draws
   1 to 8 rows. A game with 2-row bullets and 8-row aliens needs one routine.
3. **The code is straight-line.** There is no branch to mispredict (the 6502 does
   not predict, but it does pay three cycles for a taken branch), and no loop
   bookkeeping to get wrong.

Notice also that the clipped case is *cheaper* than the full one — 502 versus 670
— because the exit returns early. A loop with a counter would still pay the
counter for every row. The difference is small here because the fixed setup cost
(patching, address computation) dominates at five rows, but it grows with the
number of sprites: clipping ten sprites near the screen edge saves ten times as
much.

---

## The porting checklist

If you are moving self-modifying code between 8-bit machines, this is the order
that works:

1. **Separate the technique from the machine.** Write down what the original is
   doing in one sentence. “Patch the return path so a variable-length unrolled
   routine ends in the right place” survives. “Write `$C9` over `EXIT4`” does not.
2. **Find the equivalent instruction bytes.** `RET`/`RTS`, `NOP`/`NOP`,
   `JP (HL)`/patched `JMP`. Check the lengths: if the replacement is a different
   size, the patch site moves and the table changes.
3. **Re-check the addressing.** The original may be exploiting a screen layout,
   a memory bank or a stack trick that has no counterpart. On the Oric, the
   linear screen removed most of the Spectrum routine.
4. **Account for the stack.** The Z80 can pop 16 bits into a register pair. The
   6502 cannot. Any routine built on `POP HL` needs a table-based rewrite.
5. **Measure, and believe the measurement.** The ported routine may be slower.
   If it is, say so, and either keep the original approach on the new machine or
   explain why the technique is still worth having.
6. **Test the patch sites.** For every patched byte, assert its value before and
   after the call. A missed restore is a time bomb: the routine works until the
   day the patched instruction is executed by something else.

That last point is the one that bites in ports. The Spectrum original restores
its `NOP` after every draw, and so does this port; the test suite checks all
eight exits after every call.

---

## What was not ported

Three things from the original did not make the trip, and it is worth being
explicit about them.

* **The address table consumed by `POP HL`.** On the Z80 this is a way to read a
  16-bit value and advance a pointer in one 10-T-state instruction. On the 6502,
  reading two bytes costs two loads and two stores into a zero-page pointer. The
  port uses one pointer advanced by 40 instead, which is cheaper for a sprite
  that is drawn row by row.
* **The masked three-byte rows.** The Oric can do it, but it needs pre-shifted
  graphics and a read-modify-write per byte. That is a different article.
* **The stack-as-graphics-pointer trick.** The Z80 pops mask and graphics from
  the stack. The 6502 stack is 256 bytes, indexed by the stack pointer, and is a
  poor place to keep sprite data. The port reads graphics through a zero-page
  pointer.

The pattern is consistent: the *control flow* trick ported cleanly; the *data
movement* tricks did not. That is a useful rule of thumb. Self-modifying control
flow is about the instruction stream, which is similar on both CPUs.
Self-modifying data access is about addressing modes, which are not.

---

## Build and test

```sh
make
make test
```

Output:

```
test_port: ok (8 rows: ladder 670 cycles, loop 792 cycles)
```

The tests check the drawn pixels, the clipping row, the off-screen case, the
erase path (the same ladder pointed at a block of zeros), that every exit is
restored to `NOP`, and the cycle comparison. The demo at `start` bounces three
sprites around a HIRES screen using the ladder; like the game in Part 4, it is
CPU-tested but has not been run on hardware.

---

## Closing

Five articles ago, self-modifying code looked like a trick: write to your own
instructions and hope. It is not a trick. It is a way of moving work from run time
to setup time, and on a 1 MHz machine with 20,000 cycles per frame that trade is
often the difference between a game that moves and one that crawls.

The rules that held across all five parts:

* Patch once, use many times. Measure the break-even; it is usually a small
  number, but it is never zero.
* Put addresses in instructions when you would otherwise need a pointer you
  cannot spare, not when you merely want to save a cycle.
* Patch control flow when it removes a counter, a branch or a height check. That
  is where the wins are biggest and the code stays smallest.
* Restore what you patch, test the patch sites, and comment them like you mean
  it.
* The machine matters more than the technique. The Z80 version deleted address
  arithmetic the Oric never had; the Oric version kept the patched exit and threw
  away the stack tricks. Port the idea, not the bytes.

*Back to [Part 1](../01-basics)*
