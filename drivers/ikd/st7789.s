; ST7789 240x240 TFT on the spi bus (ikOS extension driver). The screen is a
; 30 x 30 grid of 8 x 8 pixel cells.
;
;   dev tft st7789 spi0 <dc> <cs>   declare it: the data/command and chip
;                                   select pins (pin = port * 8 + bit, e.g.
;                                   PB1 = 9, PB2 = 10)
;   io tft ctl <col> <row>          select cell (col, row), 0..29 each
;   io tft wr <color>               fill the cell with an RGB565 color
;                                   (0xF800 red, 0x07E0 green, 0x001F blue)
;
; init claims the two pins and sends SLPOUT, COLMOD 16-bit and DISPON.

.class out
.data 2
.op init setup
.op wr fill
.op ctl cell

setup:
    sys addr
    sys claim
    sys par
    sys claim
    lit 0x11                ; SLPOUT
    call cmd
    lit 0x3A                ; COLMOD
    call cmd
    lit 0x55                ; 16 bits per pixel
    call dat
    lit 0x29                ; DISPON
    call cmd
    jmp done

cell:
    arga
    lit 29
    gt
    argb
    lit 29
    gt
    or
    jnz bad                 ; col or row > 29
    arga
    st 0
    argb
    st 1
    end

fill:
    lit 0x2A                ; CASET
    call cmd
    ld 0
    call win
    lit 0x2B                ; RASET
    call cmd
    ld 1
    call win
    lit 0x2C                ; RAMWR
    call cmd
    lit 64                  ; [n] pixels
px:
    arga
    call word
    lit 1
    sub
    dup
    jnz px
    drop
done:
    sys par                 ; deselect
    lit 1
    sys setp
    end

; [c] -> []  window c*8 .. c*8+7 as two 16-bit coordinates.
win:
    lit 8
    mul
    dup
    call word
    lit 7
    add
; [v] -> []  v as a 16-bit word, high byte first.
word:
    dup
    lit 8
    shr
    call dat
dat:
    sys spi
    drop
    ret

; [v] -> []  select the chip and send a command byte (D/C low).
cmd:
    sys par
    lit 0
    sys setp
    sys addr
    lit 0
    sys setp
    sys spi
    drop
    sys addr
    lit 1
    sys setp
    ret

bad:
    sys badarg
