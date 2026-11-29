; Test driver: `wr v` sets the duty of the pwm channel given as the device's
; n1 through `sys pwm`, which faults (fault 6, VMF_IO) when no pwm device serves it.
.class out
.op wr dim
dim:
    sys addr
    arga
    sys pwm
    end
