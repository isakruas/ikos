; HD44780 character LCD behind a PCF8574 i2c backpack (ikOS extension driver).
; Backpack wiring: P0 RS, P1 RW, P2 EN, P3 backlight, P4..P7 data D4..D7.
;
;   dev lcd hd44780 i2c0 27   declare it (address in hex)
;   io lcd wr <c>             print character c; 10 (newline) moves to row 2
;   io lcd ctl 0              clear the screen and home the cursor
;   io lcd ctl 1 <p>          move the cursor to DDRAM address p (row 2 = 64)
;   say hi >@lcd              anything printed can be redirected to it
;
; init runs the 4-bit power-on sequence, then 2 lines, display on, cursor
; off, left to right, clear. Each nibble is one bus write with EN high and
; one with EN low; every step is checked (fault 11 on a missing chip).

.class chr
.op init setup
.op wr char
.op ctl cmd

.equ ST_START 0x08
.equ ST_SLAW  0x18
.equ ST_DATA  0x28

setup:
    lit 1
    sys sleep               ; > 40 ms after power-on
    lit 0x33                ; nibbles 3, 3 (8-bit interface)
    call cmdb
    lit 0x32                ; nibbles 3, 2: 4-bit interface
    call cmdb
    lit 0x28                ; 2 lines, 5x8 font
    call cmdb
    lit 0x0C                ; display on, cursor off
    call cmdb
    lit 0x06                ; entry mode: increment
    call cmdb
    lit 0x01                ; clear
    jmp last

char:
    arga
    lit 10
    eq
    jz data
    lit 0xC0                ; newline: row 2
    jmp last
data:
    arga
    lit 1
    jmp byte

cmd:
    arga
    lit 1
    gt
    jnz bad                 ; ctl 0 or 1 only
    arga
    jz clear
    argb
    lit 0x80
    or                      ; set DDRAM address
    jmp last
clear:
    lit 0x01
last:
    call cmdb
    end

; [v] -> []  command byte (RS = 0).
cmdb:
    lit 0
; [v rs] -> []  high nibble, then low nibble.
byte:
    over
    lit 4
    shr
    over
    call nib                ; [v rs]
    swap
    lit 15
    and
    swap
; [n rs] -> []  one nibble: write it with EN high, then with EN low.
nib:
    lit 8                   ; backlight
    or
    swap
    lit 4
    shl
    or                      ; [d]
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
    dup
    lit 4                   ; EN
    or
    call txok
    call txok
    sys stop
    ret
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
