; SSD1306 128x64 monochrome OLED on an i2c bus (ikOS extension driver).
;
;   dev oled ssd1306 i2c0 3C  declare it (address in hex)
;   io oled ctl <x> <p>       move to column x (0..127) of page p (0..7, a
;                             band of 8 pixel rows)
;   io oled wr <v>            draw v as 8 vertical pixels (bit 0 on top) and
;                             step to the next column (then the next page)
;
; init: display off, charge pump on, horizontal addressing, display on, then
; clears the screen (1024 zero bytes; the pointer wraps back to column 0 of
; page 0). Every bus step is checked (fault 11 on a missing chip).

.class out
.op init setup
.op wr draw
.op ctl move

.equ ST_START 0x08
.equ ST_SLAW  0x18
.equ ST_DATA  0x28

setup:
    lit 0                   ; command stream
    call open
    lit 6                   ; [i]: the table is sent last byte first
init1:
    lit 1
    sub
    dup
    ldc boot
    call txok
    dup
    jnz init1
    sys stop
    dup                     ; [0 0]
    call setw               ; whole screen from (0, 0)
    lit 0
    lit16 1024              ; [v n]: clear
fill:
    lit 0x40                ; data stream
    call open
fill1:
    over
    call txok
    lit 1
    sub
    dup
    jnz fill1
    sys stop
    drop
    drop
    end

draw:
    arga
    lit 1
    jmp fill

move:
    arga
    lit 127
    gt
    argb
    lit 7
    gt
    or
    jnz bad                 ; x > 127 or p > 7
    argb
    arga                    ; falls into setw; its ret ends the op

; [p x] -> []  column window x..127, page window p..7.
setw:
    lit 0
    call open
    lit 0x21
    call txok
    call txok
    lit 127
    call txok
    lit 0x22
    call txok
    call txok
    lit 7
    call txok
    sys stop
    ret

; [ctrl] -> []  START, SLA+W, control byte.
open:
    sys start
    lit ST_START
    eq
    jz fail
    sys addr
    dup
    add                     ; SLA+W
    sys tx
    lit ST_SLAW
    eq
    jz fail
txok:
    sys tx
    lit ST_DATA
    eq
    jz fail
    ret

bad:
    sys badarg

fail:
    sys stop
    sys fail

boot:
    .byte 0xAF, 0x00, 0x20, 0x14, 0x8D, 0xAE   ; sent from the end
