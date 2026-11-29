# ikOS test disk: every bus built-in.
dev uart0 uart 9600
dev i2c0 i2c
dev disk0 at24 i2c0 50
dev spi0 spi
dev adc0 adc
dev gpio gpio
con uart0
