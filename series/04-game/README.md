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
