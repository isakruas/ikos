; PCF8574 8-bit I/O expander, I2C address 0x20 (ikOS loadable driver).
;
;   io pcf8574 i            drive all pins high (quasi-bidirectional inputs)
;   io pcf8574 r            read the pins; the value is printed
;   io pcf8574 w <v>        write <v> to the port
;   io pcf8574 c <bit> <l>  set pin <bit> (0..7) to level <l>, keeping the others
;
; data[0] holds the last value written, so `c` can change one pin without
; reading the port back. Every bus step is checked; if the expander does not
; acknowledge, the op ends with fault 11 (device error) and data[0] keeps the
; last value that was actually written.

.equ ADDR     0x20
.equ ST_START 0x08         ; TWSR: START sent
.equ ST_SLAW  0x18         ; TWSR: SLA+W sent, ACK received
.equ ST_DATA  0x28         ; TWSR: data byte sent, ACK received
.equ ST_SLAR  0x40         ; TWSR: SLA+R sent, ACK received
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
    sys start
    lit ST_START
    call expect
    lit ADDR*2
    sys tx
    lit ST_SLAW
    call expect
    dup
    sys tx
    lit ST_DATA
    call expect
    sys stop
    st 0
    end

read:
    sys start
    lit ST_START
    call expect
    lit ADDR*2+1
    sys tx
    lit ST_SLAR
    call expect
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

; [status wanted] -> []; ends the op with a device error unless they match.
expect:
    eq
    jz nodev
    ret
nodev:
    sys fail
