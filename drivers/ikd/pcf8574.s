; PCF8574 8-bit I/O expander on an i2c bus (ikOS extension driver).
;
;   dev out pcf8574 i2c0 20   declare it (address in hex)
;   io out rd                 the levels of the eight pins
;   io out wr <v>             drive the pins with <v> (1 = released/high)
;   io out ctl <n> <b>        set pin <n> (0..7) to <b>, keeping the others
;
; init releases all pins (0xFF), which also checks that the chip answers.
; The last value written is kept in data[0] and only updated once the chip
; has acknowledged it. Every bus step is checked; a failed step ends the
; operation with fault 11 (device error) after releasing the bus.

.class out
.data 1
.op init init
.op rd read
.op wr write
.op ctl pin

.equ ST_START  0x08         ; TWSR: START sent
.equ ST_SLAW   0x18         ; TWSR: SLA+W sent, ACK received
.equ ST_DATA   0x28         ; TWSR: data byte sent, ACK received
.equ ST_SLAR   0x40         ; TWSR: SLA+R sent, ACK received

init:
    lit 0xFF
    jmp put
write:
    arga
put:                        ; [v] -> port, remembered in data[0]
    lit 0
    call select
    dup
    sys tx
    lit ST_DATA
    eq
    jz fail
    sys stop
    st 0
    end

read:
    lit 1
    call select
    sys rxn
    sys stop
    end                     ; [v] is the result

pin:
    lit 1
    arga
    lit 7
    and
    shl                     ; [mask]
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

; [rw] -> []  START and SLA+rw, both acknowledged.
select:
    sys start
    lit ST_START
    eq
    jz fail
    dup
    sys addr
    lit 2
    mul
    add                     ; [rw sla]
    sys tx                  ; [rw st]
    swap
    lit ST_SLAR-ST_SLAW
    mul
    lit ST_SLAW
    add
    eq
    jz fail
    ret

fail:
    sys stop
    sys fail
