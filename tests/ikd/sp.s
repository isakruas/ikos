; Test driver: `wr` tries to write the stack pointer (SPL, data address 0x5D),
; which is outside the driver I/O window (fault 6). `rd` underflows the
; operand stack (fault 2).
.op rd under
.op wr evil
evil:
    lit 0x5D
    lit 0
    sys out
    end
under:
    add
    end
