; ===========================================================================
;  intro.s -- Self-modifying code on the Oric, article 1
;
;  Three of the four basic moves, all visible on a text screen:
;    1. a patched immediate operand       (the countdown digit)
;    2. a patched absolute address        (the bouncing block)
;    3. a patched store used to erase      (the same instruction, reused)
;
;  Build:  make          (ca65 / ld65 from cc65)
;  Link:   $0500, text screen at $BB80
; ===========================================================================
.setcpu "6502"

SCREEN      = $BB80             ; 40 x 28 character screen
TEXT        = $EC21             ; ROM entry: select TEXT mode
ATTR_TEXT   = $1A               ; serial attribute: text, 50 Hz
SPACE       = $20
BLOCK       = $A0               ; inverse-video space: solid 6x8 block

BOUNCE_ROW  = 12
BOUNCE_ATTR = SCREEN + BOUNCE_ROW * 40
BOUNCE_MIN  = BOUNCE_ATTR + 1   ; first character cell of the row
BOUNCE_MAX  = 37                ; last cell we use (leaves the tail alone)
COUNT_CELL  = SCREEN + 4 * 40 + 2

; Zero page scratch.  The Oric ROM keeps its own variables well below
; $B0, so everything from $B0 to $BF is ours to use.
ptr         = $B0               ; 2 bytes: general screen pointer
pos         = $B2               ; block column, 0..37
dir         = $B3               ; 0 = right, 1 = left
cd_count    = $B4               ; countdown iterations left

.export start, clear_screen, print_banner, countdown, digit, delay
.export bounce_step, advance, store_cell, cell, pos, dir

.segment "CODE"

; ---------------------------------------------------------------------------
; Entry point
; ---------------------------------------------------------------------------
start:
        jsr TEXT
        jsr clear_screen

        lda #<(SCREEN + 41)     ; row 1, first character cell
        sta ptr
        lda #>(SCREEN + 41)
        sta ptr+1
        jsr print_banner

        jsr countdown

        lda #0
        sta pos
        sta dir
main_loop:
        jsr bounce_step
        jmp main_loop

; ---------------------------------------------------------------------------
; clear_screen -- $1A attribute at the start of every row, spaces after it
; ---------------------------------------------------------------------------
clear_screen:
        lda #<SCREEN
        sta ptr
        lda #>SCREEN
        sta ptr+1
        ldx #28
row_loop:
        ldy #0
        lda #ATTR_TEXT
        sta (ptr),y
        iny
        lda #SPACE
col_loop:
        sta (ptr),y
        iny
        cpy #40
        bne col_loop
        lda ptr                 ; ptr += 40
        clc
        adc #40
        sta ptr
        bcc no_carry
        inc ptr+1
no_carry:
        dex
        bne row_loop
        rts

; ---------------------------------------------------------------------------
; print_banner -- (ptr) points at the first cell, Y walks the string
; ---------------------------------------------------------------------------
print_banner:
        ldy #0
next_char:
        lda banner,y
        beq banner_done
        sta (ptr),y
        iny
        bne next_char
banner_done:
        rts

; ---------------------------------------------------------------------------
; countdown -- writes 9,8,...,0 by decrementing the *operand byte* of the
; LDA immediate.  No counter variable is read: the instruction carries it.
; ---------------------------------------------------------------------------
countdown:
        lda #10
        sta cd_count            ; X and Y belong to delay, so count in RAM
count_loop:
digit:  lda #'9'                ; digit+1 is the byte we patch
        sta COUNT_CELL
        jsr delay
        dec digit+1             ; 9 -> 8 -> ... -> 0 -> '/'
        dec cd_count
        bne count_loop
        rts

; ---------------------------------------------------------------------------
; bounce_step -- one animation frame
;
; The "cell" instruction is the entire sprite engine: its 16-bit operand is
; the current screen address.  Erase where the block is, move the operand,
; draw the block there.  No address is ever computed at draw time.
; ---------------------------------------------------------------------------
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

; ---------------------------------------------------------------------------
; advance -- patch the operand of "sta cell" to BOUNCE_MIN + pos
; ---------------------------------------------------------------------------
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

; ---------------------------------------------------------------------------
; delay -- roughly 12 * 256 * 5 cycles (~15 ms at 1 MHz)
; ---------------------------------------------------------------------------
delay:
        ldy #12
outer:
        ldx #0
inner:
        dex
        bne inner
        dey
        bne outer
        rts

banner:
        .byte "SELF-MODIFYING CODE ON THE ORIC", 0
