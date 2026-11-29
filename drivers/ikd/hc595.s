; 74HC595 shift register on the spi bus (ikOS extension driver): eight
; outputs set by one byte, copied to the outputs on the latch pin's rising
; edge.
;
;   dev sr hc595 spi0 <latch>     declare it with its latch (RCLK) pin
;                                 (pin = port * 8 + bit, e.g. PB2 = 10)
;   io sr wr <v>                  outputs Q7..Q0 = bits 7..0 of v
;   io sr rd                      the value last written
;
; init claims the latch pin and clears the outputs.

.class out
.data 1
.op init setup
.op wr put
.op rd get

setup:
    sys addr
    sys claim
    lit 0
    jmp put1
put:
    arga
put1:
    dup
    st 0
    sys addr
    lit 0
    sys setp
    sys spi
    drop
    sys addr
    lit 1
    sys setp
    end

get:
    ld 0
    end
