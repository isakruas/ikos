; LM75 temperature sensor, I2C address 0x48 (ikOS loadable driver).
;
;   io lm75 r      print the temperature in 0.5 degC steps, e.g. "25.5"
;   io lm75 w <v>  write <v> to the configuration register
;
; Every bus step is checked; if the sensor does not acknowledge, the op ends
; with fault 11 (device error).

.equ ADDR    0x48
.equ SLA_W   ADDR*2
.equ SLA_R   ADDR*2+1
.equ ST_START 0x08         ; TWSR: START sent
.equ ST_RSTART 0x10        ; TWSR: repeated START sent
.equ ST_SLAW 0x18          ; TWSR: SLA+W sent, ACK received
.equ ST_DATA 0x28          ; TWSR: data byte sent, ACK received
.equ ST_SLAR 0x40          ; TWSR: SLA+R sent, ACK received

.op rd read
.op wr config

read:
    sys start
    lit ST_START
    call expect
    lit SLA_W
    sys tx
    lit ST_SLAW
    call expect
    lit 0                  ; pointer register -> temperature
    sys tx
    lit ST_DATA
    call expect
    sys start              ; repeated start, then read two bytes
    lit ST_RSTART
    call expect
    lit SLA_R
    sys tx
    lit ST_SLAR
    call expect
    sys rxa                ; [msb]
    sys rxn                ; [msb lsb]
    sys stop
    lit 7
    shr                    ; [msb half]
    swap
    sex                    ; [half msb_signed]
    lit 1
    shl
    or                     ; [t2]  temperature in half degrees, signed
    dup
    lit16 0x8000
    and
    jz positive
    lit '-'
    sys putc
    lit 0
    swap
    sub                    ; [-t2]
positive:
    dup
    lit 1
    shr
    sys putu               ; whole degrees
    lit '.'
    sys putc
    lit 1
    and
    lit 5
    mul
    sys putu               ; tenths: 0 or 5
    lit 10
    sys putc
    end

config:
    sys start
    lit ST_START
    call expect
    lit SLA_W
    sys tx
    lit ST_SLAW
    call expect
    lit 1                  ; pointer register -> configuration
    sys tx
    lit ST_DATA
    call expect
    arga
    sys tx
    lit ST_DATA
    call expect
    sys stop
    end

; [status wanted] -> []; ends the op with a device error unless they match.
expect:
    eq
    jz nodev
    ret
nodev:
    sys fail
