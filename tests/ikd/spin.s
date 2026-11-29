; Test driver: `rd` never returns, so the kernel must stop it when the
; instruction budget runs out (fault 5).
.op rd spin
spin:
    jmp spin
