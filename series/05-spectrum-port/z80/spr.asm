; ---------------------------------------------------------------------------
;  Reference: the ZX Spectrum technique this port is based on.
;
;  Old Machinery, "ZX Sprites" (2014)
;  http://oldmachinery.blogspot.com/2014/04/zx-sprites.html
;
;  Not assembled.  It is here to read next to port.s.
;
;  One pixel row of a 24-pixel-wide masked sprite.  The row drawing code is
;  repeated for every row of the sprite; each copy has its own ENTRYn label
;  and is followed by an EXITn byte which is normally NOP.
;
;  To draw a sprite clipped to N rows, the program:
;    1. writes RET ($C9) over EXITn
;    2. loads HL with ENTRYn
;    3. does JP (HL)
;  The routine draws from row n to the bottom of the sprite and returns.
;  Afterwards the caller puts NOP ($00) back over EXITn.
; ---------------------------------------------------------------------------

; stack points at the sprite graphics (mask and gfx interleaved)
; DE = destination screen address
; BC = address table pointer

ENTRY0:
        ld a,e                  ; remember the screen address for the
        ld (bc),a               ; fast copy pass
        inc bc
        ld a,d
        ld (bc),a
        inc bc

        ld a,(de)               ; three bytes per row
        pop hl                  ; mask and graphics in one pop
        and a,l
        or a,h
        ld (de),a
        inc e

        ld a,(de)
        pop hl
        and a,l
        or a,h
        ld (de),a
        inc e

        ld a,(de)
        pop hl
        and a,l
        or a,h
        ld (de),a

EXIT0:
        nop                     ; overwritten with RET to end here

        dec e                   ; next pixel row
        dec e
        inc d
        ; ... and at a Spectrum character row boundary, different code
