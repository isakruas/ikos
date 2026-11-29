; PCF8574 8-bit I/O expander, I2C address 0x20 (ikOS loadable driver).
;
;   io pcf8574 i            drive all pins high (quasi-bidirectional inputs)
;   io pcf8574 r            read the pins; the value is printed
;   io pcf8574 w <v>        write <v> to the port
;   io pcf8574 c <bit> <l>  set pin <bit> (0..7) to level <l>, keeping the others
;
; data[0] holds the last value written, so `c` can change one pin without
; reading the port back.

.equ ADDR 0x20
.data 1

.op init init
.op rd read
.op wr write
.op ctl pin

init:
    lit 0xFF
    jmp put

write:
    arga
put:                       ; [v] -> port, remembered in data[0]
    dup
    st 0
    sys start
    lit ADDR*2
    sys tx
    drop
    sys tx
    drop
    sys stop
    end

read:
    sys start
    lit ADDR*2+1
    sys tx
    drop
    sys rxn
    sys stop
    end                    ; [v] is the result

pin:
    lit 1
    arga
    lit 7
    and
    shl                    ; [mask]
    argb
    jz low
    ld 0
    or
    jmp put
low:
    not
    ld 0
    and
    jmp put
