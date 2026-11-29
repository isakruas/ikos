; LM75 temperature sensor on an i2c bus (ikOS extension driver).
;
;   dev temp lm75 i2c0 48     declare it (address in hex)
;   io temp rd                temperature in tenths of a degree C, signed
;                             (resolution 0.5 C: 255 = 25.5 C, -55 = -5.5 C)
;   io temp wr <v>            write <v> to the configuration register
;
; init checks that the chip acknowledges its address. Every bus step is
; checked against its TWSR status; a step that fails ends the operation with
; fault 11 (device error) after releasing the bus.

.class val
.signed
.op init probe
.op rd read
.op wr config

.equ ST_START  0x08         ; TWSR: START sent
.equ ST_RSTART 0x10         ; TWSR: repeated START sent
.equ ST_SLAW   0x18         ; TWSR: SLA+W sent, ACK received
.equ ST_DATA   0x28         ; TWSR: data byte sent, ACK received
.equ ST_SLAR   0x40         ; TWSR: SLA+R sent, ACK received (= ST_SLAW + 0x28)

probe:
    lit 0
    call select
    sys stop
    end

read:
    lit 0
    call select
    lit 0                   ; pointer register -> temperature
    call txok
    lit 1
    call select             ; repeated START, read two bytes
    sys rxa                 ; [msb]
    sys rxn                 ; [msb lsb]
    sys stop
    lit 7
    shr                     ; [msb half]
    swap
    sex                     ; [half msb_signed]
    lit 1
    shl
    or                      ; [t2]  half degrees, signed
    lit 5
    mul                     ; [t10] tenths of a degree
    end

config:
    lit 0
    call select
    lit 1                   ; pointer register -> configuration
    call txok
    arga
    call txok
    sys stop
    end

; [rw] -> []  START (or repeated START) and SLA+rw, both acknowledged.
select:
    sys start               ; [rw st]
    dup
    lit ST_START
    eq
    swap
    lit ST_RSTART
    eq
    or
    jz fail                 ; [rw]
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
    add                     ; [st want]
    eq
    jz fail
    ret

; [v] -> []  send a data byte, acknowledged.
txok:
    sys tx
    lit ST_DATA
    eq
    jz fail
    ret

fail:
    sys stop
    sys fail
