# Self-Modifying Code on the Oric

## Part 4 — A Game

*Part 4 of 5. Previous: [Writing Instructions](../03-codegen) · Next: [Porting from the Spectrum](../05-spectrum-port)*

## What the source covers, and how to build it

| File | What it contains |
|---|---|
| `src/breaker.s` | The whole game in one file: `start` and `frame` for the main loop, `new_game` / `init_bricks` / `draw_score_strip`, the VIA keyboard scanner (`scan_col`, `read_input`), the paddle (`move_paddle`, `clear_paddle_band`, `draw_paddle`), the rect walker `draw_rect3` with its three patched stores, `mul40`, `brick_xy`, `draw_bricks`, and the ball in `reset_ball`, `move_ball` and `ball_collide`, whose screen address lives inside `ball_cell`. |
| `tests/test_breaker.py` | Checks the 8,000-byte clear, the brick map and its `(y-24)/8` / `(x-2)/4` pitch, the rect walker's three bytes per row and +80 row step, the ball's erase and redraw, a brick collision and score, paddle and wall bounces, and that a whole frame runs to completion. |

```sh
make            # build/breaker.bin
make test       # run the tests
```

`ca65` and `ld65` from [cc65](https://cc65.github.io/) assemble and link;
Python 3 with [py65](https://github.com/mnaberez/py65) runs the tests. The
binary links at `$0500`; pack it into a TAP or disk image and `CALL #500` on an
Oric or in Oricutron.

---

The previous three parts built small demonstrations. This one builds a game:
**Oric Breaker**, a Breakout variant in 240×200 HIRES, with a paddle, a ball, a
36-brick wall and a keyboard scanner that talks to the VIA and the AY-3-8912
directly.

It exists to show where self-modifying code actually belongs in a game loop: not
as a curiosity in a subroutine, but as the representation of the moving objects.
The ball is a screen address living inside the instruction that draws it. The
paddle and the bricks are drawn by a patched store that walks down the screen 40
bytes at a time. The score strip is cleared by patching one `STA` operand.

Controls: **LEFT** and **RIGHT** arrows move, **SPACE** starts a new game after
the ball is lost.

---

## The screen is the world model, mostly

The game keeps the minimum of state:

| Variable | Meaning |
|---|---|
| `ball_x`, `ball_y` | byte column 0–39, row 0–199 |
| `ball_dx`, `ball_dy` | 0/1 flags: right/left, down/up |
| `pad_x` | paddle's left byte column, 0–37 |
| `bricks[36]` | 1 alive, 0 destroyed |
| `score` | bricks destroyed |
| `ball_cell` | the patched store that draws the ball |

Everything else is geometry. The wall is a 9×4 grid of bricks, each three bytes
wide (18 pixels) and six rows tall, starting at column 2 and row 24, with a
four-byte and eight-row pitch:

```
brick column = (x - 2) / 4
brick row    = (y - 24) / 8
index        = row * 9 + column
```

Both divisions are shifts, which is the only reason the brick layout uses a pitch
of 4 and 8 rather than something that looks better. A 6502 has no divide
instruction, and a collision routine that runs every frame cannot afford repeated
subtraction.

The paddle is three bytes wide at row 176. The ball is one byte. The ball moves
one byte and one row per frame, so it travels diagonally at 45 degrees, bouncing
off the walls, the paddle, the top and the bricks.

---

## The ball is an instruction

`ball_cell` is an `STA abs` whose operand is the ball's current screen address:

```asm
plot_ball:
ball_cell:
        sta SCREEN
        rts
```

To erase the ball, store zero there. To draw it, store `$7F`. To move it, change
the address, not the coordinates:

```asm
move_ball:
        lda #0
        jsr plot_ball
        jsr ball_next_pos
        lda #PIXEL
        jsr plot_ball
        jsr ball_collide
        rts
```

`ball_next_pos` updates `ball_y`/`ball_x` for the collision code and, in the same
pass, adds or subtracts 1 or 40 to the operand:

```asm
addr_add:                       ; A = delta, add to ball_cell operand
        clc
        adc ball_cell+1
        sta ball_cell+1
        bcc aa_done
        inc ball_cell+2
aa_done:
        rts
```

The two representations must stay in step. That is the cost of this design: two
sources of truth. The test suite checks them against each other after every kind
of move:

```python
assert ball_addr() == SCREEN + 97 * 40 + 21, hex(ball_addr())
```

If the address and the coordinates disagree, the ball is drawn in one place and
collides in another, which is exactly the kind of bug that is invisible in a
screenshot and obvious in a test.

The reward is that drawing costs one instruction. `STA abs` is four cycles. There
is no row multiply, no pointer, no index, no page-cross penalty. The address is
already where it is needed.

---

## A rect walker for the paddle and the wall

Bricks and the paddle are rectangles three bytes wide. `draw_rect3` sets up
`bar0`, `bar1` and `bar2` — three independent patched stores — and then walks
them down the screen:

```asm
dr_row:
        lda bar0+1
        clc
        adc #1
        sta bar1+1
        lda bar0+2
        adc #0
        sta bar1+2
        ...
        lda bar_val
bar0:   sta SCREEN
        lda bar_val
bar1:   sta SCREEN
        lda bar_val
bar2:   sta SCREEN

        lda bar0+1              ; advance one text row
        clc
        adc #40
        sta bar0+1
        bcc dr_next
        inc bar0+2
dr_next:
        dey
        bne dr_row
```

Only `bar0` is advanced. `bar1` and `bar2` are re-derived from it at the top of
each row, which is cheaper than three independent 16-bit additions and keeps the
three stores exactly one byte apart. The loop counter is Y; the address is in the
instructions.

Measured: **399 cycles for the paddle (3×3)** and **659 cycles for a brick (3×6)**
including a fixed-cost row multiply. Redrawing the paddle twice per frame (erase
and draw) is under 800 cycles — about 4% of a frame.

The wall is drawn once at the start of a game, so its 28,430 cycles do not appear
in the frame budget. The whole `new_game` sequence — clear the screen, draw 36
bricks, draw the score strip, place the paddle and ball — takes 31,722 cycles,
about 1.5 frames. A short pause before play starts is normal in this genre.

---

## Clearing a brick's score cell

The score strip is a row of 36 bytes at `$A000 + 8*40 + 2`, one per brick. It is
a progress bar, not a number, because a number would need a font and a division
routine and this is a game about a ball.

When a brick dies, its cell is cleared by a patched store:

```asm
        txa                     ; blank its cell in the score strip
        clc
        adc #<SCORE_STRIP
        sta score_cell+1
        lda #>SCORE_STRIP
        adc #0
        sta score_cell+2
        lda #0
score_cell:
        sta SCORE_STRIP
```

One patch per brick, one store. It is a small thing, but it is the same pattern
as the ball and the paddle: compute an address once, put it in an instruction,
use it.

---

## Reading the keyboard without the ROM

The Oric keyboard is a passive 8×8 matrix. It is scanned by selecting a row on
VIA port B bits 0–2, selecting a column on the AY-3-8912's I/O port (register
14), and reading VIA port B bit 3. A 1 means the key at that row and column is
pressed.

The ROM scans it a hundred times a second and stores the result in its system
variables, but a game wants three specific keys and wants them now. `scan_col`
does one intersection:

```asm
scan_col:                       ; X = column mask, active low
        lda #$0E
        sta VIA_PORTA
        lda #$FF
        sta VIA_PCR             ; BDIR + BC1: address latch
        lda #$DD
        sta VIA_PCR
        stx VIA_PORTA
        lda #$FD
        sta VIA_PCR             ; BC1 low: write data
        lda #$DD
        sta VIA_PCR
        lda #KEY_ROW
        sta VIA_PORTB
        ldy #6                  ; let the matrix settle
sc_settle:
        dey
        bne sc_settle
        lda VIA_PORTB
        and #$08
        rts
```

Row 4 holds space at column 0, left arrow at column 5 and right arrow at column
7. The masks are `$FE`, `$DF` and `$7F`, because the PSG port selects a column
with negative logic.

Two hardware details matter. `DDRB` must be `$F7` so that PB0–2 are outputs and
PB3 is an input, and interrupts should be off while the game owns the keyboard:

```asm
        lda #$F7                ; PB0-2 outputs, PB3 input
        sta VIA_DDRB
        lda #$FF
        sta VIA_DDRA
        sei                     ; we poll the keyboard ourselves
```

With interrupts disabled the ROM's 100 Hz handler stops scanning and stop
decrementing its timers. That is fine for a game that never exits; it would not be
fine for a program that returns to BASIC, which is why this is a game and not a
utility.

There is a `LDY #6 / DEY / BNE` settle loop because the matrix is not
instantaneous. The value is empirical; the OSDK's own sample uses a similar
delay. If keys feel unreliable on real hardware, this is the first number to
increase.

---

## The frame budget

Measured in the test harness, at 1 MHz:

| Work | Cycles |
|---|---|
| Keyboard, paddle, ball, collisions, draw | ~1,500 |
| Frame delay | ~17,000 |
| **Total frame** | **18,533** |

That is about 54 frames per second, close to the 50 Hz PAL rate. The delay is
deliberately dominant: game logic is cheap, and a fixed frame rate makes the
game playable on a machine whose speed depends on how many sprites are on the screen.

For comparison, a single `move_ball` — erase, patch, draw, collide — is **181
cycles**. That is 0.9% of a frame. The self-modifying representation is not the
expensive part of this game; the delay is.

---

## Two bugs that measuring found

Both were invisible in the code review and obvious in the cycle counts.

**X was not safe across `mul40`.** `draw_bricks` used X as its loop index, called
`brick_xy`, then `draw_rect3`, which calls `mul40`, which uses X as the high byte
of the product. The index was destroyed and the loop never terminated. The test
for `new_game` now exists specifically to catch this: it asserts that the call
returns and that all 36 bricks are alive.

**The row multiply was O(y).** The first version of `mul40` added 40 in a loop,
`y` times. At row 195 that is 1,800 cycles, which turned a 400-cycle paddle
redraw into a 2,000-cycle one. The fixed version computes `y*40` as `(y*8) +
(y*32)` with shifts, in about 60 cycles at any row:

```asm
mul40:
        sta tmp_y
        lda #0
        sta mul_hi
        lda tmp_y               ; (mul_hi,mul_lo) = y*8
        asl a
        rol mul_hi
        asl a
        rol mul_hi
        asl a
        rol mul_hi
        sta mul_lo
        lda mul_lo              ; (mul_hi2,mul_lo2) = y*32
        sta mul_lo2
        lda mul_hi
        sta mul_hi2
        asl mul_lo2
        rol mul_hi2
        asl mul_lo2
        rol mul_hi2
        lda mul_lo
        clc
        adc mul_lo2
        sta mul_lo
        lda mul_hi
        adc mul_hi2
        tax
        lda mul_lo
        rts
```

The lesson is not really about self-modifying code. It is that a 1 MHz machine
punishes any algorithm whose cost depends on a coordinate, because coordinates
range over the whole screen. Fixed-cost arithmetic is worth the extra code.

---

## Testing a game without an Oric

The tests use py65, load the linked binary at `$0500`, and call the game's
subroutines directly. There is no VIA, no PSG and no ULA; keyboard reads return
zero, which is exactly the "no keys pressed" case.

The suite checks:

* `clear_screen` clears all 8,000 bytes.
* `init_bricks` fills 36 entries; `brick_xy` maps index 10 to column 1, row 1.
* `draw_rect3` writes exactly three bytes per row, and `bar0` ends 80 bytes
  further down after two rows.
* `reset_ball` puts the address inside the instruction.
* `move_ball` keeps the address and the coordinates in agreement, and erases
  behind itself.
* `ball_collide` removes brick 0, bounces the ball, increments the score and
  clears the right score cell while leaving its neighbour alone.
* The paddle and the right wall bounce.
* `new_game` returns (the X-clobber regression).
* A whole `frame` runs to completion.

That is not the same as playing the game. It does not check that the sprites are
visible on a real ULA, that the keyboard matrix is wired as documented, or that
the frame rate feels right. Those need an Oric or Oricutron, and this repository
has not been run on either — the code is assembled and tested at the CPU level,
not played.

---

## Building and running

```sh
make
make test
```

The binary is linked at `$0500`. Pack it into a TAP or disk image with your
usual toolchain, load it, and `CALL #500`. It takes over the machine: `SEI`, HIRES
mode, raw screen writes. Reset to get back to BASIC.

---

## Where to take it

The structure is deliberately small enough to extend:

* **Sound.** The AY-3-8912 is already being written to for the keyboard; a bounce
  effect is three register writes. Remember that the PSG port is shared with the
  keyboard column select.
* **Multiple balls.** The ball state is eight bytes; the patched store is the
  only shared resource. Two balls need two patched stores, or a save/restore of
  the operand around each draw.
* **Levels.** `bricks` is 36 bytes. A level is 36 bytes of table plus a `new_game`
  that copies it in. The drawing code does not change.
* **A real score.** A 6×8 digit font can be copied from the character set at
  `$B400` (TEXT mode) or `$9800` (HIRES) and drawn with the same rect walker,
  using a patched store per digit cell.
* **Pre-shifted sprites.** The ball is one byte and has no horizontal alignment
  problem. A wider sprite would need either four pre-shifted copies or a mask and
  a shift; Part 5 discusses the masking.

*Next: [Part 5 — Porting from the Spectrum](../05-spectrum-port)*
