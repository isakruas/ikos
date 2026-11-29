# Booted from 0x56 by the setup area.
dev uart0 uart 9600
dev i2c0 i2c
dev disk0 at24 i2c0 56
con uart0
run etc/rc
