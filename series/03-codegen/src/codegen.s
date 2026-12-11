; ===========================================================================
;  codegen.s -- Self-modifying code on the Oric, article 3
;
;  Writing instructions, not just operands:
;
;    gen_copy    -- emit an unrolled LDA/STA pair per byte, then run it
;    gen_fill    -- emit LDA #value / STA abs per byte
;    select      -- patch a JMP operand instead of using JMP (indirect)
;
;  Generated code lives in codebuf, inside this program's own RAM.
; ===========================================================================
.setcpu "6502"

src         = $B0               ; 2 bytes
dst         = $B2               ; 2 bytes
gen_ptr     = $B4               ; 2 bytes: where the next emitted byte goes
emit_addr   = $B6               ; 2 bytes: address for emit_abs
len         = $B8
fill_value  = $B9
loop_y      = $BA

.export start, gen_copy, gen_fill, execute, select, loop_copy
.export codebuf, gen_ptr, src, dst, len, fill_value, emit_addr
.export handler_a, handler_b, handler_c, jmp_patch, call_selected

.segment "CODE"

start:
        lda #<table
        sta src
        lda #>table
        sta src+1
        lda #$00
        sta dst
        lda #$20
        sta dst+1
        lda #16
        sta len
        jsr gen_copy
        jsr execute
        rts

; ---------------------------------------------------------------------------
; emit_abs -- write "opcode abs" at (gen_ptr), advance gen_ptr by 3
;             A = opcode, emit_addr = operand
; ---------------------------------------------------------------------------
emit_abs:
        ldy #0
        sta (gen_ptr),y
        iny
        lda emit_addr
        sta (gen_ptr),y
        iny
        lda emit_addr+1
        sta (gen_ptr),y
        iny
        tya
        clc
        adc gen_ptr
        sta gen_ptr
        bcc emit_done
        inc gen_ptr+1
emit_done:
        rts

emit_rts:
        ldy #0
        lda #$60
        sta (gen_ptr),y
        iny
        tya
        clc
        adc gen_ptr
        sta gen_ptr
        bcc emit_rts_done
        inc gen_ptr+1
emit_rts_done:
        rts

; ---------------------------------------------------------------------------
; gen_copy -- build: LDA src+i / STA dst+i  for i = 0..len-1, then RTS
; ---------------------------------------------------------------------------
gen_copy:
        lda #<codebuf
        sta gen_ptr
        lda #>codebuf
        sta gen_ptr+1
        ldx #0
gc_loop:
        cpx len
        beq gc_end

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

        inx
        bne gc_loop
gc_end:
        jsr emit_rts
        rts

; ---------------------------------------------------------------------------
; gen_fill -- build: LDA #value / STA dst+i  for i = 0..len-1, then RTS
; ---------------------------------------------------------------------------
gen_fill:
        lda #<codebuf
        sta gen_ptr
        lda #>codebuf
        sta gen_ptr+1
        ldx #0
gf_loop:
        cpx len
        beq gf_end

        lda #$A9                ; LDA immediate
        ldy #0
        sta (gen_ptr),y
        iny
        lda fill_value
        sta (gen_ptr),y
        iny
        tya
        clc
        adc gen_ptr
        sta gen_ptr
        bcc gf_no_carry
        inc gen_ptr+1
gf_no_carry:

        txa                     ; emit_addr = dst + i
        clc
        adc dst
        sta emit_addr
        lda dst+1
        adc #0
        sta emit_addr+1
        lda #$8D                ; STA absolute
        jsr emit_abs

        inx
        bne gf_loop
gf_end:
        jsr emit_rts
        rts

; ---------------------------------------------------------------------------
; execute -- the generated program is just a subroutine
; ---------------------------------------------------------------------------
execute:
        jsr codebuf
        rts

; ---------------------------------------------------------------------------
; loop_copy -- the honest alternative: 18 cycles per byte
; ---------------------------------------------------------------------------
loop_copy:
        ldy #0
lc_loop:
        lda (src),y
        sta (dst),y
        iny
        cpy len
        bne lc_loop
        rts

; ---------------------------------------------------------------------------
; select -- SMC dispatch.  Patch the operand of one JMP instead of keeping
; an address in zero page and using an indirect jump.
; ---------------------------------------------------------------------------
select:
        ; A = 0,1,2 -> handler address
        cmp #1
        beq sel_b
        bcs sel_c
        lda #<handler_a
        sta jmp_patch+1
        lda #>handler_a
        sta jmp_patch+2
        rts
sel_b:
        lda #<handler_b
        sta jmp_patch+1
        lda #>handler_b
        sta jmp_patch+2
        rts
sel_c:
        lda #<handler_c
        sta jmp_patch+1
        lda #>handler_c
        sta jmp_patch+2
        rts

call_selected:
jmp_patch:
        jmp handler_a

handler_a:
        lda #$A1
        sta $B0
        rts
handler_b:
        lda #$B2
        sta $B0
        rts
handler_c:
        lda #$C3
        sta $B0
        rts

; ---------------------------------------------------------------------------
; Generated code is written here.  512 bytes holds 64 copy pairs + RTS.
; ---------------------------------------------------------------------------
codebuf:
        .res 512

table:
        .byte 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16
