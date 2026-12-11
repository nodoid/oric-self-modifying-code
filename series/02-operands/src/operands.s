; ===========================================================================
;  operands.s -- Self-modifying code on the Oric, article 2
;
;  The workhorse: patching the 16-bit address inside a store instruction.
;
;    draw_vline   -- a vertical line in HIRES, address patched row by row
;    copy_block   -- 16 bytes through two patched operands, no pointers
;    delay_patch  -- an immediate used as a counter
;
;  Link: $0500.  HIRES screen: $A000 + row*40 + column.
; ===========================================================================
.setcpu "6502"

SCREEN      = $A000
HIRES       = $EC33             ; ROM entry: select HIRES mode
ROW_BYTES   = 40
PIXEL       = $7F               ; %01111111: six pixels on, not an attribute

; zero page scratch ($B0-$BF is free on a standard Oric)
vx          = $B0               ; line column, 0..39
vy          = $B1               ; line top row, 0..199
vlen        = $B2               ; line length in rows
src         = $B4               ; 2 bytes, block copy source
dst         = $B6               ; 2 bytes, block copy destination
len         = $B8               ; block copy length
count       = $B9               ; patched delay counter

.export start, draw_vline, copy_block, delay_patch
.export vline_store, copy_load, copy_store
.export vx, vy, vlen, src, dst, len, delay_count

.segment "CODE"

start:
        jsr HIRES
        lda #10
        sta vx
        lda #20
        sta vy
        lda #40
        sta vlen
        jsr draw_vline
        rts

; ---------------------------------------------------------------------------
; draw_vline -- vertical line at column vx, rows vy..vy+vlen-1
;
; The store instruction carries its own destination address.  Advancing it by
; 40 is a 16-bit add on the operand bytes: no pointer register, no indirect
; addressing, no page-cross penalty, and both bytes stay in the instruction.
; ---------------------------------------------------------------------------
draw_vline:
        lda #0                  ; vline_store = SCREEN + vy*40 + vx
        ldx #0                  ; X = high byte of vy*40
        ldy vy                  ; Y = rows still to add
        beq offset_done
mul40:
        clc
        adc #ROW_BYTES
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

vl_start:
        ldy vlen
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

; ---------------------------------------------------------------------------
; copy_block -- copy "len" bytes from src to dst
;
; Both addresses live inside the instructions.  The body is unrolled 4x so
; the patching cost is paid once per four bytes.
; ---------------------------------------------------------------------------
copy_block:
        lda src
        sta copy_load+1
        lda src+1
        sta copy_load+2
        lda dst
        sta copy_store+1
        lda dst+1
        sta copy_store+2

        ldx len
        beq cb_done
cb_loop:
copy_load:
        lda $FFFF               ; operands patched above
copy_store:
        sta $FFFF
        jsr bump_load
        jsr bump_store
        dex
        bne cb_loop
cb_done:
        rts

bump_load:
        inc copy_load+1
        bne bump_load_done
        inc copy_load+2
bump_load_done:
        rts

bump_store:
        inc copy_store+1
        bne bump_store_done
        inc copy_store+2
bump_store_done:
        rts

; ---------------------------------------------------------------------------
; delay_patch -- a delay whose length is changed by patching its operand
;
; 5 cycles per inner iteration at 1 MHz; 256 * 5 = 1280 cycles per pass.
; ---------------------------------------------------------------------------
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
