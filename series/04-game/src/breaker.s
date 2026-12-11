; ===========================================================================
;  breaker.s -- Self-modifying code on the Oric, article 4
;
;  A small but complete game: ORIC BREAKER.
;
;  Self-modifying code carries the moving objects:
;    * the ball's screen address lives inside "ball_cell"
;    * the paddle and bricks are drawn by three patched stores that walk
;      down the screen 40 bytes at a time
;    * the score strip is cleared by patching a single STA operand
;
;  Controls: LEFT / RIGHT arrows move, SPACE starts a new game.
;  Build: make    Run: see README (needs an Oric or Oricutron)
; ===========================================================================
.setcpu "6502"

SCREEN      = $A000
HIRES       = $EC33
VIA_PORTB   = $0300
VIA_DDRB    = $0302
VIA_DDRA    = $0303
VIA_PCR     = $030C
VIA_PORTA   = $030F

PIXEL       = $7F               ; six pixels on, never an attribute byte
KEY_ROW     = 4                 ; arrows and space live on matrix row 4
COL_SPACE   = $FE
COL_LEFT    = $DF
COL_RIGHT   = $7F

BRICK_COLS  = 9
BRICK_ROWS  = 4
BRICK_COUNT = BRICK_COLS * BRICK_ROWS
BRICK_X0    = 2
BRICK_Y0    = 24
BRICK_DX    = 4
BRICK_DY    = 8
BRICK_W     = 3
BRICK_H     = 6
BRICK_END   = BRICK_Y0 + BRICK_ROWS * BRICK_DY

PADDLE_Y    = 176
PADDLE_W    = 3
PADDLE_MAX  = 40 - PADDLE_W
SCORE_Y     = 8
SCORE_STRIP = SCREEN + SCORE_Y * 40 + 2

; zero page ($B0-$BF)
ptr         = $B0
pad_x       = $B2
ball_x      = $B3
ball_y      = $B4
ball_dx     = $B5               ; 0 = right, 1 = left
ball_dy     = $B6               ; 0 = down, 1 = up
input       = $B7               ; bit 0 fire, 1 left, 2 right
tmp_idx     = $B8
tmp_row     = $B9
tmp_y       = $BA
bar_x       = $BB
bar_y       = $BC
bar_h       = $BD
bar_val     = $BE
score       = $BF
brick_i     = $C0               ; early guess at a pointer; X is not safe here
mul_lo      = $C1
mul_hi      = $C2
mul_lo2     = $C3
mul_hi2     = $C4

.export start, frame, init_bricks, draw_bricks, draw_rect3, reset_ball
.export move_ball, ball_collide, move_paddle, new_game, clear_screen
.export brick_xy, ball_cell, bar0, bar1, bar2, bricks, plot_ball
.export ball_x, ball_y, ball_dx, ball_dy, pad_x, input, score
.export bar_x, bar_y, bar_h, bar_val, draw_score_strip, set_ball_cell, brick_i
.export read_input, draw_paddle, clear_paddle_band

.segment "CODE"

; ---------------------------------------------------------------------------
start:
        jsr HIRES
        sei                     ; we poll the keyboard ourselves
        lda #$F7                ; PB0-2 outputs, PB3 input
        sta VIA_DDRB
        lda #$FF
        sta VIA_DDRA
        jsr clear_screen
        jsr new_game
main_loop:
        jsr frame
        jmp main_loop

; ---------------------------------------------------------------------------
; new_game -- bricks, score strip, paddle, ball
; ---------------------------------------------------------------------------
new_game:
        jsr init_bricks
        jsr draw_bricks
        jsr draw_score_strip
        jsr clear_paddle_band
        lda #18
        sta pad_x
        jsr draw_paddle
        jsr reset_ball
        lda #0
        sta score
        rts

init_bricks:
        ldx #0
        lda #1
ib_loop:
        sta bricks,x
        inx
        cpx #BRICK_COUNT
        bne ib_loop
        rts

draw_score_strip:
        ldx #0
        lda #PIXEL
dss_loop:
        sta SCORE_STRIP,x
        inx
        cpx #BRICK_COUNT
        bne dss_loop
        rts

; ---------------------------------------------------------------------------
; frame -- one tick of the game
; ---------------------------------------------------------------------------
frame:
        jsr read_input
        jsr move_paddle
        jsr move_ball
        jsr frame_delay
        rts

; ---------------------------------------------------------------------------
; Keyboard: select a column on the PSG's port A (register 14), a row on
; VIA PB0-2, then read PB3.  1 = pressed.
; ---------------------------------------------------------------------------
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

read_input:
        lda #0
        sta input
        ldx #COL_SPACE
        jsr scan_col
        beq ri_left
        lda #1
        sta input
ri_left:
        ldx #COL_LEFT
        jsr scan_col
        beq ri_right
        lda input
        ora #2
        sta input
ri_right:
        ldx #COL_RIGHT
        jsr scan_col
        beq ri_done
        lda input
        ora #4
        sta input
ri_done:
        rts

; ---------------------------------------------------------------------------
; move_paddle
; ---------------------------------------------------------------------------
move_paddle:
        lda input
        and #2
        beq mp_right
        lda pad_x
        beq mp_done
        dec pad_x
        jmp mp_redraw
mp_right:
        lda input
        and #4
        beq mp_done
        lda pad_x
        cmp #PADDLE_MAX
        bcs mp_done
        inc pad_x
mp_redraw:
        jsr clear_paddle_band
        jsr draw_paddle
mp_done:
        rts

clear_paddle_band:
        lda #PADDLE_Y
        jsr mul40
        clc
        adc #<SCREEN
        sta ptr
        txa
        adc #>SCREEN
        sta ptr+1
        ldx #PADDLE_H
cpb_row:
        ldy #0
        lda #0
cpb_col:
        sta (ptr),y
        iny
        cpy #40
        bne cpb_col
        lda ptr
        clc
        adc #40
        sta ptr
        bcc cpb_nc
        inc ptr+1
cpb_nc:
        dex
        bne cpb_row
        rts

PADDLE_H = 3

draw_paddle:
        lda pad_x
        sta bar_x
        lda #PADDLE_Y
        sta bar_y
        lda #PADDLE_H
        sta bar_h
        lda #PIXEL
        sta bar_val
        jsr draw_rect3
        rts

; ---------------------------------------------------------------------------
; draw_rect3 -- three bytes wide, bar_h rows, value bar_val, at (bar_x,bar_y)
;
; Three patched stores walk down the screen; bar1 and bar2 are just bar0+1
; and bar0+2, so only one 16-bit address is ever added to.
; ---------------------------------------------------------------------------
draw_rect3:
        lda bar_y
        jsr mul40
        clc
        adc #<SCREEN
        sta bar0+1
        txa
        adc #>SCREEN
        sta bar0+2
        lda bar0+1
        clc
        adc bar_x
        sta bar0+1
        bcc dr_base
        inc bar0+2
dr_base:
        ldy bar_h
dr_row:
        lda bar0+1
        clc
        adc #1
        sta bar1+1
        lda bar0+2
        adc #0
        sta bar1+2
        lda bar0+1
        clc
        adc #2
        sta bar2+1
        lda bar0+2
        adc #0
        sta bar2+2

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
        rts

; ---------------------------------------------------------------------------
; mul40 -- A = y, returns A/X = y*40 (16 bit)
;
; Fixed cost: y*40 = (y*8) + (y*32).  A loop that adds 40 y times costs about
; 1,800 cycles at the bottom of the screen; this costs about 60 everywhere.
; ---------------------------------------------------------------------------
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

; ---------------------------------------------------------------------------
; brick_xy -- A = brick index -> bar_x, bar_y for its top-left byte
; ---------------------------------------------------------------------------
brick_xy:
        sta tmp_idx
        lda #0
        sta tmp_row
bx_div9:
        lda tmp_idx
        cmp #BRICK_COLS
        bcc bx_split
        sec
        sbc #BRICK_COLS
        sta tmp_idx
        inc tmp_row
        jmp bx_div9
bx_split:
        lda tmp_idx
        asl a
        asl a
        clc
        adc #BRICK_X0
        sta bar_x
        lda tmp_row
        asl a
        asl a
        asl a
        clc
        adc #BRICK_Y0
        sta bar_y
        rts

draw_bricks:
        lda #0
        sta brick_i             ; mul40 inside draw_rect3 destroys X
db_loop:
        ldy brick_i
        lda bricks,y
        beq db_next
        tya
        jsr brick_xy
        lda #BRICK_H
        sta bar_h
        lda #PIXEL
        sta bar_val
        jsr draw_rect3
db_next:
        inc brick_i
        lda brick_i
        cmp #BRICK_COUNT
        bne db_loop
        rts

; ---------------------------------------------------------------------------
; Ball
; ---------------------------------------------------------------------------
reset_ball:
        lda #20
        sta ball_x
        lda #96
        sta ball_y
        lda #0
        sta ball_dx
        sta ball_dy
        jsr set_ball_cell
        rts

set_ball_cell:
        lda ball_y
        jsr mul40
        clc
        adc #<SCREEN
        sta ball_cell+1
        txa
        adc #>SCREEN
        sta ball_cell+2
        lda ball_cell+1
        clc
        adc ball_x
        sta ball_cell+1
        bcc sbc_done
        inc ball_cell+2
sbc_done:
        rts

; The whole ball: one patched store.
plot_ball:
ball_cell:
        sta SCREEN
        rts

; ---------------------------------------------------------------------------
; move_ball -- erase, move, draw, then resolve collisions
; ---------------------------------------------------------------------------
move_ball:
        lda #0
        jsr plot_ball
        jsr ball_next_pos
        lda #PIXEL
        jsr plot_ball
        jsr ball_collide
        rts

ball_next_pos:
        lda ball_dy
        bne bn_up
        inc ball_y
        lda #40
        jsr addr_add
        lda ball_y
        cmp #196
        bcs bn_game_over
        jmp bn_horizontal
bn_up:
        dec ball_y
        lda #40
        jsr addr_sub
        lda ball_y
        cmp #2
        bcs bn_horizontal
        lda #0                  ; hit the ceiling
        sta ball_dy
bn_horizontal:
        lda ball_dx
        bne bn_left
        inc ball_x
        lda #1
        jsr addr_add
        lda ball_x
        cmp #38
        bcc bn_done
        lda #1                  ; hit the right wall
        sta ball_dx
        rts
bn_left:
        dec ball_x
        lda #1
        jsr addr_sub
        lda ball_x
        bne bn_done
        lda #0                  ; hit the left wall
        sta ball_dx
bn_done:
        rts
bn_game_over:
        jsr wait_fire
        jsr new_game
        rts

addr_add:                       ; A = delta, add to ball_cell operand
        clc
        adc ball_cell+1
        sta ball_cell+1
        bcc aa_done
        inc ball_cell+2
aa_done:
        rts

addr_sub:                       ; A = delta, subtract from ball_cell operand
        sta tmp_idx
        lda ball_cell+1
        sec
        sbc tmp_idx
        sta ball_cell+1
        bcs as_done
        dec ball_cell+2
as_done:
        rts

wait_fire:
        jsr frame_delay
        jsr read_input
        lda input
        and #1
        beq wait_fire
        rts

; ---------------------------------------------------------------------------
; ball_collide -- paddle band, then the brick grid
; ---------------------------------------------------------------------------
ball_collide:
        lda ball_y
        cmp #PADDLE_Y
        bcc bc_bricks
        cmp #PADDLE_Y + PADDLE_H + 1
        bcs bc_bricks
        lda ball_x
        cmp pad_x
        bcc bc_bricks
        sec
        sbc pad_x
        cmp #PADDLE_W
        bcs bc_bricks
        lda #1                  ; bounce up off the paddle
        sta ball_dy
        rts

bc_bricks:
        lda ball_y
        sec
        sbc #BRICK_Y0
        bcc bc_done
        cmp #BRICK_ROWS * BRICK_DY
        bcs bc_done
        lsr a
        lsr a
        lsr a
        sta tmp_row
        lda ball_x
        sec
        sbc #BRICK_X0
        bcc bc_done
        cmp #BRICK_COLS * BRICK_DX
        bcs bc_done
        lsr a
        lsr a
        sta tmp_idx

        lda tmp_row             ; index = row*9 + col
        asl a
        asl a
        asl a
        sta tmp_y
        lda tmp_row
        clc
        adc tmp_y
        clc
        adc tmp_idx
        tax

        lda bricks,x
        beq bc_done
        lda #0
        sta bricks,x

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

        lda ball_dy             ; bounce vertically
        eor #1
        sta ball_dy
        inc score
bc_done:
        rts

; ---------------------------------------------------------------------------
; frame_delay -- about 18,000 cycles, i.e. roughly 50 frames a second
; ---------------------------------------------------------------------------
frame_delay:
        ldy #14
fd_outer:
        ldx #0
fd_inner:
        dex
        bne fd_inner
        dey
        bne fd_outer
        rts

; ---------------------------------------------------------------------------
clear_screen:
        lda #<SCREEN
        sta ptr
        lda #>SCREEN
        sta ptr+1
        ldx #200
cs_row:
        ldy #0
        lda #0
cs_col:
        sta (ptr),y
        iny
        cpy #40
        bne cs_col
        lda ptr
        clc
        adc #40
        sta ptr
        bcc cs_nc
        inc ptr+1
cs_nc:
        dex
        bne cs_row
        rts

bricks:
        .res BRICK_COUNT
