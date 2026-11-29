; MPU6050 accelerometer/gyroscope on an i2c bus (ikOS extension driver).
;
;   dev imu mpu6050 i2c0 68   declare it (address in hex)
;   io imu rd <n>             signed raw reading n: 0..2 acceleration X/Y/Z
;                             (16384 = 1 g at +-2 g), 3 temperature
;                             (t / 340 + 36.53 C), 4..6 rotation X/Y/Z
;                             (131 = 1 deg/s at +-250 deg/s)
;
; init clears SLEEP in PWR_MGMT_1, which also checks that the chip answers.
; Every bus step is checked; a failed step ends the op with fault 11.

.class val
.signed
.op init wake
.op rd read

.equ ST_START  0x08
.equ ST_RSTART 0x10
.equ ST_SLAW   0x18
.equ ST_DATA   0x28
.equ ST_SLAR   0x40

wake:
    lit 0
    call select
    lit 0x6B                ; PWR_MGMT_1
    call txok
    lit 0
    call txok
    sys stop
    end

read:
    arga
    lit 6
    gt
    jnz bad                 ; n > 6
    lit 0
    call select
    arga
    lit 2
    mul
    lit 0x3B                ; ACCEL_XOUT_H + 2n
    add
    call txok
    lit 1
    call select
    sys rxa                 ; [hi]
    lit 8
    shl
    sys rxn
    or                      ; [hi:lo]
    sys stop
    end

; [rw] -> []  START (or repeated START) and SLA+rw, both acknowledged.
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
