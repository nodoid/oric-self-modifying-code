# Self-Modifying Code on the Oric

## Part 1 — The 1 MHz Advantage

*Part 1 of 5. Next: [Patching Operands](../02-operands)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/intro.s` | A TEXT-mode demonstration: clears the screen, prints a banner, counts from 9 to 0 by patching the operand of `LDA #`, then bounces a solid block along row 12 by patching the operand of `STA`. The store is reused to erase the block behind itself. |
| `src/opcode_patch.s` | The third move. `ADC #imm` and `EOR #imm` are both two bytes, so writing one opcode byte turns an adder into an exclusive-or without moving anything. |
| `tests/test_intro.py` | Loads the linked binary into py65, checks the countdown really ends on `0`, that the block moves one cell per step and is erased behind itself. |
| `tests/test_opcode.py` | Checks the patched opcode is `$69` in one mode and `$49` in the other. |

```sh
make            # build/intro.bin and build/opcode_patch.bin
make test       # run both test files
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. Both
binaries link at `$0500`.

---

In 1983 a British company called Tangerine Computer Systems released the Oric-1.
It was a small, cheap, slightly odd home computer built around a MOS 6502A running
at 1 MHz, with 16K or 48K of RAM, a 6522 VIA for I/O, an AY-3-8912 for sound and
a custom ULA that turned a slice of ordinary RAM into a 40×28 text display or a
240×200 bitmap. A year later the Atmos arrived with a better keyboard, the same
architecture and the same 1 MHz.

There were no sprites. There was no hardware scrolling. There was no blitter, no
DMA, no separate video memory. The screen was just bytes in the same RAM the
program ran from, and every pixel had to be moved by the CPU, one instruction at
a time, at one million cycles per second. A PAL frame lasts 20 milliseconds, so a
whole frame — game logic, sound, keyboard, drawing — had to fit into about
20,000 cycles.

In that environment, self-modifying code was not a party trick. It was one of the
few ways to make a 6502 do things it had no instructions for.

This series is about that technique on the Oric: what it is, how to write it, how
to measure it, how to use it in a game, and how to port it from the machine where
it was most heavily used — the ZX Spectrum.

---

## A very short history

The 6502 was designed in 1975 by a small team led by Chuck Peddle. Its great idea
was to be cheap: a processor that cost a fraction of a 6800 or a Z80, fast enough
for a home computer and simple enough to wire to almost anything. It ended up in
the Apple II, the Commodore PET, VIC-20 and 64, the BBC Micro, the Atari 8-bit
machines, the NES and, of course, the Oric.

Self-modifying code appeared on the 6502 almost immediately, because the
instruction set invites it. Instructions are one opcode byte followed by zero,
one or two operand bytes. Both live in the same address space as data. There is
no instruction cache, no write protection on RAM and no penalty for writing to
the bytes you are about to execute. If you can compute a number, you can write it
into an instruction.

By the early eighties the practice was normal in game and demo code across all
these machines: patching addresses into copy loops, building unrolled drawing
code, turning instructions into other instructions to select behaviour, and
generating entirely new routines at load time. On the Oric it was common for a
program to copy a ROM routine into RAM and patch it, because the ROM itself
cannot be written to and the ROM's assumptions (a particular screen mode, a
particular zero-page layout) were often wrong for a game.

The Oric's own ROM is full of code written for the machine's built-in editor and
BASIC, not for games. It occupies `$C000`–`$FFFF` and is read-only. That single
fact defines the first rule of this series: **self-modifying code must live in
RAM**.

---

## The Oric memory map

Everything in this series assumes a standard 48K Oric-1 or Atmos. The layout that
matters:

| Range | Contents |
|---|---|
| `$0000`–`$00FF` | Zero page. The ROM uses the low part; `$B0`–`$CF` is a safe scratch area for our examples. |
| `$0100`–`$01FF` | Hardware stack. |
| `$0200`–`$02FF` | ROM system variables. |
| `$0300`–`$030F` | 6522 VIA: keyboard, timers, printer, tape. |
| `$0500`–`$97FF` | Free RAM. Every example here links at `$0500`. |
| `$9800`–`$9FFF` | Character set copy used in HIRES mode. |
| `$A000`–`$BF3F` | HIRES screen: 200 lines of 40 bytes, 6 pixels per byte. |
| `$B400`–`$BBFF` | Character set copy used in TEXT mode. |
| `$BB80`–`$BFDF` | TEXT screen: 28 lines of 40 bytes (overlaps the HIRES area). |
| `$C000`–`$FFFF` | BASIC ROM. Read-only. |

Two ROM entry points are used all through the series:

* `JSR $EC21` — switch to TEXT mode.
* `JSR $EC33` — switch to HIRES mode.

They are the same routines the BASIC `TEXT` and `HIRES` commands call. Calling
them directly means our programs start in a known video mode without needing
BASIC.

The HIRES screen is worth understanding now, because it is where most of the
drawing in this series happens. It is linear:

```
address = $A000 + row * 40 + column
```

200 rows, 40 bytes per row, six pixels per byte. A byte with bit 5 or bit 6 clear
is not a pixel byte at all but a *serial attribute* — the mechanism the ULA uses
to change ink, paper, blinking and video mode inline. So a pixel byte normally
has bit 6 set, and bit 7 inverts the six pixels. `$7F` is six pixels on; `$40` is
six pixels off but still a pixel byte.

No character-row interleaving, no thirds of the screen, no page-boundary
address arithmetic. This linearity is going to matter a great deal in Part 5,
where we port code written for a machine that had none of it.

---

## What self-modifying code is on a 6502

Take a store instruction:

```
8D 61 BD      STA $BD61
```

`$8D` is the opcode. `$61` and `$BD` are the operand: the address, low byte
first. The CPU reads all three bytes from memory every time it executes the
instruction. Nothing is cached. If we write `$62` over the `$61`, the same
instruction now stores to `$BD62`.

That is the whole idea. The instruction is a mutable data structure with a
three-byte layout, and the CPU is obligingly re-reading it every time.

Four moves cover almost everything:

1. **Patch an immediate.** `LDA #$09` is `A9 09`. Decrement the second byte and
   the instruction loads something else. The value needs no variable and no
   memory read: the instruction is the variable.
2. **Patch an address.** Change the two operand bytes of `LDA abs`, `STA abs`,
   `JMP abs` or `JSR abs`. This replaces an indirect access and frees the
   zero-page pointer you would otherwise need.
3. **Patch an opcode.** `NOP` (`$EA`) becomes `RTS` (`$60`) to end a routine
   early; `ADC` (`$69`) becomes `EOR` (`$49`) to change an operation without
   touching its operand. Both instructions keep their length, so nothing moves.
4. **Generate code.** Write whole instruction sequences into a RAM buffer and
   call them. This is the subject of Part 3.

The examples in this repository use the first three. The fourth gets its own
article because it changes how you think about a program: code stops being
something fixed at assembly time and becomes something the program builds.

---

## Reading the code

There are two programs here.

### `src/intro.s` — a countdown and a bouncing block

The program switches to TEXT mode, clears the screen, prints a banner, counts
from 9 to 0 by patching the operand of an `LDA #` instruction, and then bounces a
solid block along row 12 by patching the operand of an `STA` instruction.

The countdown is the smallest possible demonstration:

```asm
countdown:
        lda #10
        sta cd_count
count_loop:
digit:  lda #'9'                ; digit+1 is the byte we patch
        sta COUNT_CELL
        jsr delay
        dec digit+1             ; 9 -> 8 -> ... -> 0 -> '/'
        dec cd_count
        bne count_loop
        rts
```

`digit` is the address of the `LDA`. `digit+1` is its operand. Ten executions
write ten different characters, and there is no digit variable anywhere.

The bouncing block is the important one, because it is a complete miniature
sprite engine:

```asm
bounce_step:
        lda #SPACE
        jsr store_cell          ; erase where the block is now
        jsr advance
        lda #BLOCK
        jsr store_cell          ; draw it at the new address
        jsr delay
        rts

; The patched instruction.  Its operand is the current screen address; the
; routine itself never computes an address, it just executes the patch.
store_cell:
cell:   sta BOUNCE_MIN
        rts
```

`advance` moves the block one cell, then rebuilds the 16-bit address in
`cell+1`/`cell+2`:

```asm
advance:
        lda dir
        bne move_left
        inc pos                 ; move first...
        lda pos
        cmp #BOUNCE_MAX
        bcc patch
        lda #1                  ; ...then bounce at the right edge
        sta dir
        jmp patch
move_left:
        dec pos
        bne patch
        lda #0                  ; bounce at the left edge
        sta dir
patch:
        lda pos                 ; ...and only now patch the store
        clc
        adc #<BOUNCE_MIN
        sta cell+1
        lda #>BOUNCE_MIN
        adc #0
        sta cell+2
        rts
```

The 16-bit add is the part people get wrong. The low byte is added with `CLC`;
the high byte is added with the carry from that addition, which is why there is
no `CLC` before `ADC #0`. Get it wrong and the block jumps 256 bytes at some
point during the animation — always at the least convenient moment.

### `src/opcode_patch.s` — one instruction, two behaviours

`ADC #imm` and `EOR #imm` are both two-byte instructions:

```
69 05     ADC #$05
49 0F     EOR #$0F
```

The second program selects one or the other by writing the opcode byte:

```asm
apply:
        clc
op:     adc #$00                ; op is the opcode address; op+1 the operand
        rts
```

`set_mode` writes `$69` or `$49` to `op` and the matching value to `op+1`. The
layout never moves, the call site never changes, and the CPU does not know that
the instruction was different a moment ago.

This is the trick behind a lot of very small game code: instead of branching to
one of two handlers, patch the operation and fall through.

---

## Rules of the road

Self-modifying code has a bad reputation because it is easy to write badly.
These rules keep it manageable.

**Only in RAM.** The ROM at `$C000` cannot be written. If you copy a ROM routine
to RAM to patch it, remember that its internal `JSR`s still point into the ROM
and its zero-page assumptions are still the ROM's.

**Patch one thing at a time.** When converting working code to SMC, change one
instruction, test, then change the next. A wrong operand does not produce a
compiler error; it produces a store to a random address, possibly inside your own
code.

**Know which byte you are patching.** For `label: lda #imm`, the operand is
`label+1`. For `label: sta addr`, the low byte is `label+1` and the high byte is
`label+2`. Writing to `label` itself overwrites the opcode and the program will
do something imaginative.

**Do not rely on registers surviving.** In the first draft of `intro.s` the
countdown used X as its loop counter across a call to `delay`, which uses X for
its own loop. The result was an infinite countdown. The fix was to keep the
counter in zero page, not to make `delay` preserve X: a delay routine that
preserves X is a delay routine with less delay.

**SMC and interrupts do not mix casually.** If an interrupt handler executes the
same patched instruction, it can see a half-written address. On the Oric the ROM
timer interrupt fires 100 times a second and does keyboard scanning. Games that
take over the machine usually `SEI` first, as the game in Part 4 does.

**Re-entrancy.** A routine using a patched operand cannot call itself, and cannot
be called from an interrupt, unless it saves and restores the operand. If you
need that, the patch has to be saved like any other state.

**Implementation details change; the technique does not.** Every 6502 has the
same three-byte instruction format, but cycle counts, page-crossing behaviour and
undocumented opcodes differ. The examples here use documented instructions only
and standard NMOS 6502 timings.

**Code size and readability.** SMC saves bytes and cycles and costs clarity.
Comment the patch sites heavily. A future reader — often you, six months later —
needs to know that `cell+1` is not a typo.

---

## Building and testing

The code is assembled with `ca65` from the cc65 toolchain and linked as a raw
binary at `$0500`:

```sh
make            # build/intro.bin, build/opcode_patch.bin
make test       # run the headless py65 tests
```

The tests are ordinary Python. They load the linked binary at `$0500`, parse the
label file produced by `ld65 -Ln`, and call routines with a fake return address
on the stack. That is enough to check the countdown really ended on `0`, that the
block moved exactly one cell per frame and was erased behind itself, and that the
patched opcode is `ADC` in one mode and `EOR` in the other. No Oric emulator is
involved: the screen is just RAM.

`build/*.bin` is a raw image linked for `$0500`, the usual load address for Oric
tape software. To run it on an Oric or in an emulator, pack it into a TAP with
your usual toolchain (the OSDK tools will do it) and `CALL #500` after loading.
The code in this series is deliberately free of BASIC dependencies so that the
packaging step stays boring.

---

## What is next

Part 2 takes the address patch and makes it a workhorse: a vertical line drawer
in HIRES, a block copy with no zero-page pointers, and a delay with a patched
count. It also measures all of them, because the honest answer to "is
self-modifying code faster?" is "sometimes, and here is exactly when".

*Next: [Part 2 — Patching Operands](../02-operands)*
