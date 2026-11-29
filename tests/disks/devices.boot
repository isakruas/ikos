# Device test disk at 0x56: the 24C02 model sits at 0x50.
dev uart0 uart 9600
dev i2c0 i2c
dev disk0 at24 i2c0 56
dev rom 24c02 i2c0 50
con uart0
