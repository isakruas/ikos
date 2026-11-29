# ikOS test disk: console on the USART, root on this EEPROM.
dev uart0 uart 9600
dev i2c0 i2c
dev disk0 at24 i2c0 50
con uart0
