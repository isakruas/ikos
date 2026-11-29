# Timers, comparator and external interrupts.
dev uart0 uart 9600
dev i2c0 i2c
dev disk0 at24 i2c0 50
dev led pwm 0
dev led2 pwm 2
dev btn xint 0 2
dev cmp acmp 3
dev gpio gpio
con uart0
