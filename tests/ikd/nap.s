; Test driver: `rd` sleeps 50 ticks inside the interpreter, so another process
; finds the interpreter busy (fault 10) and resident slots locked meanwhile.
.op rd nap
nap:
    lit 50
    sys sleep
    end
