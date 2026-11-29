# ikOS test disk: extension drivers on the i2c bus.
dev uart0 uart 9600
dev i2c0 i2c
dev disk0 at24 i2c0 50
dev temp lm75 i2c0 48
dev out pcf8574 i2c0 20
con uart0
