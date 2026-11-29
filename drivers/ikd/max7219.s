; MAX7219 LED driver with an 8 x 8 matrix on the spi bus (ikOS extension
; driver). Each 16-bit packet is register then data; LOAD rising latches it.
;
;   dev mx max7219 spi0 <load>    declare it with its LOAD pin
;                                 (pin = port * 8 + bit, e.g. PB2 = 10)
;   io mx ctl <r> <v>             row r (0..7) shows the bits of v
;   io mx wr <v>                  every row shows v (0 clears)
;
; init: no BCD decode, intensity 8/16, all 8 rows scanned, out of shutdown,
; display test off, then every row cleared.

.class out
.op init setup
.op wr all
.op ctl row

setup:
    sys addr
    sys claim
    lit 0x09                ; decode mode: none
    lit 0
    call send
    lit 0x0A                ; intensity
    lit 8
    call send
    lit 0x0B                ; scan limit: 8 rows
    lit 7
    call send
    lit 0x0C                ; shutdown: normal operation
    lit 1
    call send
    lit 0x0F                ; display test: off
    lit 0
    call send
all:
    lit 8                   ; [r]: rows 8..1
all1:
    dup
    arga
    call send
    lit 1
    sub
    dup
    jnz all1
    drop
    end

row:
    arga
    lit 7
    gt
    jnz bad                 ; r > 7
    arga
    lit 1
    add
    argb
    call send
    end

; [reg v] -> []  one packet, latched by a LOAD pulse.
send:
    sys addr
    lit 0
    sys setp
    swap
    sys spi
    drop
    sys spi
    drop
    sys addr
    lit 1
    sys setp
    ret

bad:
    sys badarg
