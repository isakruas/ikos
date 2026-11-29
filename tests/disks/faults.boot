# Bus faults: disk1 NACKs writes to its upper array; temp and out are absent.
dev uart0 uart 9600
dev i2c0 i2c
dev disk0 at24 i2c0 50
dev disk1 at24 i2c0 51
dev temp lm75 i2c0 48 opt
dev out pcf8574 i2c0 20 opt
con uart0
