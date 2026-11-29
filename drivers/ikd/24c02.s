; 24C02-style serial EEPROM, 256 bytes, 8-bit word address, on an i2c bus
; (ikOS extension driver).
;
;   dev rom 24c02 i2c0 50     declare it (address in hex)
;   io rom rd <a>             the byte at a (0..255)
;   io rom wr <a> <v>         write v at a, then wait for the write cycle
;
; After a write the chip ignores its address until the cell is programmed
; (t_WR, up to 5 ms); the driver polls for the acknowledge, up to 100 tries.
; Every bus step is checked; a failed step ends the op with fault 11.

.class blk
.op init probe
.op rd read
.op wr write

.equ ST_START  0x08
.equ ST_RSTART 0x10
.equ ST_SLAW   0x18
.equ ST_DATA   0x28
.equ ST_SLAR   0x40

probe:
    lit 0
    call select
    sys stop
    end

read:
    call where
    lit 1
    call select
    sys rxn
    sys stop
    end

write:
    call where
    argb
    call txok
    sys stop
    lit 100                 ; [tries]
poll:
    sys start
    drop
    sys addr
    lit 2
    mul
    sys tx
    lit ST_SLAW
    eq
    jnz ready
    sys stop
    lit 1
    sub
    dup
    jnz poll
    jmp fail
ready:
    sys stop
    drop
    end

; [] -> []  select the chip for writing and send the word address a.
where:
    arga
    lit 255
    gt
    jnz bad
    lit 0
    call select
    arga
    call txok
    ret

select:
    sys start
    dup
    lit ST_START
    eq
    swap
    lit ST_RSTART
    eq
    or
    jz fail
    dup
    sys addr
    lit 2
    mul
    add
    sys tx
    swap
    lit ST_SLAR-ST_SLAW
    mul
    lit ST_SLAW
    add
    eq
    jz fail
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
