; Test driver: `wr` tries to write the stack pointer (SPL, data address 0x5D),
; which is outside the driver I/O window (fault 6). `rd` underflows the
; operand stack (fault 2).
.op rd under
.op wr evil
evil:
    lit 25                 ; PD1 = TXD, held by the uart device
    lit 1
    sys setp
    end
under:
    add
    end
