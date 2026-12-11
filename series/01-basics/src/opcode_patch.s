; ===========================================================================
;  opcode_patch.s -- article 1, third basic move: patch the op code itself
;
;  ADC #imm and EOR #imm are both two-byte instructions, so one byte swap
;  turns an adder into an XOR without touching the operand or the layout.
;
;    mode 0: A = A + 5
;    mode 1: A = A ^ $0F
; ===========================================================================
.setcpu "6502"

SEED = $20

result = $B4                   ; zero page scratch

.export start, set_mode, apply, op, result

.segment "CODE"

start:
        lda #SEED
        ldx #0
        jsr set_mode
        jsr apply
        sta result
        rts

; ---------------------------------------------------------------------------
; set_mode -- X = 0 selects ADC, X <> 0 selects EOR
; ---------------------------------------------------------------------------
set_mode:
        cpx #0
        bne want_xor
        lda #$69                ; ADC #imm
        sta op
        lda #$05
        sta op+1
        rts
want_xor:
        lda #$49                ; EOR #imm
        sta op
        lda #$0F
        sta op+1
        rts

; ---------------------------------------------------------------------------
; apply -- opcode and operand are both overwritten by set_mode
; ---------------------------------------------------------------------------
apply:
        clc
op:     adc #$00                ; op is the opcode address; op+1 the operand
        rts
