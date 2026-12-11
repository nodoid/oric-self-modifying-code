; ===========================================================================
;  port.s -- Self-modifying code on the Oric, article 5
;
;  A port of the self-modifying sprite routine described by Old Machinery
;  ("ZX Sprites", 2014).  The Spectrum original unrolls one pixel-row of
;  drawing code eight times and patches a NOP into a RET at the exit it
;  wants, so a sprite can be clipped without any branch or row counter.
;
;  6502 version:
;     * the same unrolled ladder and the same patched exit
;     * RTS ($60) replaces RET ($C9), NOP ($EA) replaces NOP ($00)
;     * the Oric's linear screen removes the Spectrum's character-row
;       address juggling: every row is simply +40 bytes
;
;  Sprite: 12 x 8 pixels (2 bytes per row), byte aligned.
; ===========================================================================
.setcpu "6502"

SCREEN      = $A000
HIRES       = $EC33
PIXEL       = $7F

SPR_W       = 2                 ; bytes per row
SPR_H       = 8                 ; rows in the ladder
SPR_PIXW    = SPR_W * 6         ; pixels, for the demo's edge checks

; zero page
scr         = $B0               ; 2 bytes: screen address of current row
spr_src     = $B2               ; 2 bytes: graphics pointer, +2 per row
patch_ptr   = $B4               ; 2 bytes: address of the exit byte
spr_x       = $B6
spr_y       = $B7
spr_h       = $B8               ; rows this sprite has, 1..8
spr_last    = $B9               ; last row drawn, set by spr_draw
spr_off     = $BA
tmp_y       = $BB
mul_lo      = $C1
mul_hi      = $C2
mul_lo2     = $C3
mul_hi2     = $C4

.export start, frame, spr_plot, spr_draw, spr_loop_plot, draw_row
.export entry0, exit0, exits_lo, exits_hi, ladder, blank
.export spr_x, spr_y, spr_h, spr_last, scr, spr_src, spr_data0, init_sprites
.export clear_screen, mul40

.segment "CODE"

start:
        jsr HIRES
        sei
        jsr clear_screen
        jsr init_sprites
main_loop:
        jsr frame
        jmp main_loop

; ===========================================================================
;  The ladder.  Enter at entry0; the exit that has been turned into RTS
;  returns straight to the caller of spr_plot.
;
;  The row body is inlined, like the Z80 original, because a JSR/RTS pair
;  per row would cost more than the loop counter this technique removes.
; ===========================================================================
.macro SPR_ROW
.local no_src_carry, no_scr_carry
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
        SPR_ROW
exit2:  nop
        SPR_ROW
exit3:  nop
        SPR_ROW
exit4:  nop
        SPR_ROW
exit5:  nop
        SPR_ROW
exit6:  nop
        SPR_ROW
exit7:  nop
        rts

; ---------------------------------------------------------------------------
; draw_row -- two bytes from (spr_src) to (scr), then step both pointers
; ---------------------------------------------------------------------------
draw_row:
        ldy #0
        lda (spr_src),y
        sta (scr),y
        iny
        lda (spr_src),y
        sta (scr),y
        lda spr_src             ; graphics += 2
        clc
        adc #SPR_W
        sta spr_src
        bcc dr_src_ok
        inc spr_src+1
dr_src_ok:
        lda scr                 ; screen += 40
        clc
        adc #40
        sta scr
        bcc dr_done
        inc scr+1
dr_done:
        rts

; ---------------------------------------------------------------------------
; exit address tables, used to patch and unpatch the chosen exit
; ---------------------------------------------------------------------------
exits_lo:
        .byte <exit0, <exit1, <exit2, <exit3, <exit4, <exit5, <exit6, <exit7
exits_hi:
        .byte >exit0, >exit1, >exit2, >exit3, >exit4, >exit5, >exit6, >exit7

; ---------------------------------------------------------------------------
; spr_plot -- draw, then put the exit back to NOP
; ---------------------------------------------------------------------------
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

; ---------------------------------------------------------------------------
; spr_draw -- clip, patch the exit, jump into the ladder
; ---------------------------------------------------------------------------
spr_draw:
        lda spr_y
        cmp #200
        bcc sd_visible
        lda #0
        sta spr_last
        rts
sd_visible:
        lda #199                ; rows that still fit: 199 - y
        sec
        sbc spr_y
        cmp spr_h
        bcc sd_use_it
        lda spr_h
        sec
        sbc #1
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

        lda spr_y               ; scr = SCREEN + y*40 + x
        jsr mul40
        clc
        adc #<SCREEN
        sta scr
        txa
        adc #>SCREEN
        sta scr+1
        lda scr
        clc
        adc spr_x
        sta scr
        bcc sd_go
        inc scr+1
sd_go:
        jmp entry0              ; the pending return address is spr_plot's

; ---------------------------------------------------------------------------
; spr_loop_plot -- the non-SMC alternative, for comparison
; ---------------------------------------------------------------------------
spr_loop_plot:
        lda spr_y
        cmp #200
        bcs sl_done
        lda #199
        sec
        sbc spr_y
        cmp spr_h
        bcc sl_rows
        lda spr_h
sl_rows:
        sta spr_last

        lda spr_y
        jsr mul40
        clc
        adc #<SCREEN
        sta scr
        txa
        adc #>SCREEN
        sta scr+1
        lda scr
        clc
        adc spr_x
        sta scr
        bcc sl_go
        inc scr+1
sl_go:
        ldx spr_last
        inx                     ; spr_last is a row index, count = +1
sl_loop:
        jsr draw_row
        dex
        bne sl_loop
sl_done:
        rts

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

; ===========================================================================
;  Demo: three sprites bouncing
; ===========================================================================
spr0_x:  .byte 4, 20, 34
spr0_y:  .byte 10, 60, 120
spr0_dx: .byte 0, 1, 0
spr0_dy: .byte 0, 0, 1
spr_idx: .byte 0

init_sprites:
        lda #0
        sta spr_idx
is_loop:
        ldx spr_idx
        lda spr0_x,x
        sta spr_x
        lda spr0_y,x
        sta spr_y
        lda #SPR_H
        sta spr_h
        lda #<spr_data0
        sta spr_src
        lda #>spr_data0
        sta spr_src+1
        jsr spr_plot
        inc spr_idx
        lda spr_idx
        cmp #3
        bne is_loop
        rts

frame:
        ldx #0
fr_loop:
        stx spr_idx

        ; erase at the current position
        lda spr0_x,x
        sta spr_x
        lda spr0_y,x
        sta spr_y
        lda #SPR_H
        sta spr_h
        lda #<blank
        sta spr_src
        lda #>blank
        sta spr_src+1
        jsr spr_plot

        ; move
        ldx spr_idx
        lda spr0_dx,x
        beq fr_left
        lda spr0_x,x
        cmp #38 - SPR_W + 1
        bcs fr_flip_x
        inc spr0_x,x
        jmp fr_y
fr_flip_x:
        lda #0
        sta spr0_dx,x
        jmp fr_y
fr_left:
        lda spr0_x,x
        beq fr_flip_x2
        dec spr0_x,x
        jmp fr_y
fr_flip_x2:
        lda #1
        sta spr0_dx,x

fr_y:
        ldx spr_idx
        lda spr0_dy,x
        beq fr_up
        lda spr0_y,x
        cmp #190
        bcs fr_flip_y
        inc spr0_y,x
        jmp fr_draw
fr_flip_y:
        lda #0
        sta spr0_dy,x
        jmp fr_draw
fr_up:
        lda spr0_y,x
        beq fr_flip_y2
        dec spr0_y,x
        jmp fr_draw
fr_flip_y2:
        lda #1
        sta spr0_dy,x

fr_draw:
        ldx spr_idx
        lda spr0_x,x
        sta spr_x
        lda spr0_y,x
        sta spr_y
        lda #SPR_H
        sta spr_h
        lda #<spr_data0
        sta spr_src
        lda #>spr_data0
        sta spr_src+1
        jsr spr_plot

        ldx spr_idx
        inx
        cpx #3
        beq fr_done
        jmp fr_loop
fr_done:
        jsr frame_delay
        rts

frame_delay:
        ldy #20
fd_outer:
        ldx #0
fd_inner:
        dex
        bne fd_inner
        dey
        bne fd_outer
        rts

clear_screen:
        lda #<SCREEN
        sta scr
        lda #>SCREEN
        sta scr+1
        ldx #200
cs_row:
        ldy #0
        lda #0
cs_col:
        sta (scr),y
        iny
        cpy #40
        bne cs_col
        lda scr
        clc
        adc #40
        sta scr
        bcc cs_nc
        inc scr+1
cs_nc:
        dex
        bne cs_row
        rts

; 12x8 sprite, two bytes per row.  Bit 6 is the "this is a pixel byte"
; flag in HIRES; bit 7 would invert the colours.
spr_data0:
        .byte $7F, $7E
        .byte $7F, $7F
        .byte $4F, $7F
        .byte $47, $7F
        .byte $43, $7F
        .byte $41, $7F
        .byte $7F, $7F
        .byte $7F, $7E

blank:
        .res 16
