; Seven-segment digit on eight consecutive GPIO pins, segment a on the first
; pin, then b..g and the decimal point (ikOS extension driver).
;
;   dev d7 seg7 <pin>             declare it with the pin of segment a
;                                 (pin = port * 8 + bit, e.g. PA0 = 0)
;   io d7 wr <d>                  show hex digit d (0..15)
;   io d7 ctl 0 <bits>            light the segments in bits (bit 0 = a,
;                                 bit 7 = point)
;
; init claims the eight pins, makes them outputs and blanks the digit.
; Segments are lit by a high level (common cathode).

.class out
.op init setup
.op wr digit
.op ctl raw

setup:
    lit 8                   ; [n]
claim:
    lit 1
    sub
    dup
    sys addr
    add
    sys claim
    dup
    jnz claim
    jmp show                ; [0]: blank
digit:
    arga
    lit 15
    gt
    jnz bad
    arga
    ldc font
    jmp show
raw:
    arga
    jnz bad                 ; only ctl 0
    argb
show:                       ; [bits] -> each bit to its pin
    lit 8
seg:
    lit 1
    sub                     ; [bits i]
    over
    over
    shr
    lit 1
    and                     ; [bits i bit]
    over
    sys addr
    add
    swap
    sys setp
    dup
    jnz seg
    drop
    drop
    end
bad:
    sys badarg

font:
    .byte 0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07
    .byte 0x7F, 0x6F, 0x77, 0x7C, 0x39, 0x5E, 0x79, 0x71
