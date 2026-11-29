; LM75 temperature sensor, I2C address 0x48 (ikOS loadable driver).
;
;   io lm75 r      print the temperature in 0.5 degC steps, e.g. "25.5"
;   io lm75 w <v>  write <v> to the configuration register

.equ ADDR    0x48
.equ SLA_W   ADDR*2
.equ SLA_R   ADDR*2+1

.op rd read
.op wr config

read:
    sys start
    lit SLA_W
    sys tx
    drop
    lit 0                  ; pointer register -> temperature
    sys tx
    drop
    sys start              ; repeated start, then read two bytes
    lit SLA_R
    sys tx
    drop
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
    lit SLA_W
    sys tx
    drop
    lit 1                  ; pointer register -> configuration
    sys tx
    drop
    arga
    sys tx
    drop
    sys stop
    end

