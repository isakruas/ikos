# ikOS - a small multitasking kernel in the ik language for 8-bit AVR.
# Copyright (C) 2026 The ikOS Authors
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
#
# SPDX-License-Identifier: GPL-3.0-or-later
# Serial-bus commands: SPI transfer and I2C (TWI) read/write. Wraps std/spi and
# std/twi. SPI master is initialised on first use.

@cmd_spi($arg: u16) {
    ? $arg == 0 {
        @eperr()
        return
    }
    ram ptr u8 $f = SPI_READY
    ? *$f == 0 {
        @spi_init_master_raw()
        1 -> *$f
    }
    ram ptr u8 $a = $arg
    ram imut $r: u8 = @spi_transfer(@_hex16($a) & 0xFF)
    @putm(MSG_0X)
    @put_hex($r)
    @nl()
}

# adc <0-7>   read a 10-bit conversion (0..1023) from one ADC channel
@cmd_adc($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram ptr u8 $a = $arg
    ram imut $ch: u8 = @atoi($a) & 0x07
    @adc_init()
    @put_u16(@adc_read($ch))
    @nl()
}

# i2c w <addr> <byte>   write one byte
# i2c r <addr>          read one byte
# Errors (`?`) when the slave does not acknowledge its address or the byte.
@cmd_i2c($arg: u16) {
    ? $arg == 0 { @eperr() return }
    ram imut $r1: u16 = @_split($arg)
    ? $r1 == 0 { @eperr() return }
    ram ptr u8 $op = $arg
    ram imut $r2: u16 = @_split($r1)
    ram ptr u8 $ap = $r1
    ram imut $sla: u8 = (@_hex16($ap) & 0x7F) * 2
    switch *$op {
        119 -> { # 'w'
            ? $r2 == 0 { @eperr() return }
            ram ptr u8 $bp = $r2
            ? @i2c_select($sla) == 0 { @eperr() return }
            ? @i2c_tx(@_hex16($bp) & 0xFF) != I2C_ST_DATAW {
                @i2c_stop()
                @eperr()
                return
            }
            @i2c_stop()
            @putm(MSG_OK)
        }
        114 -> { # 'r'
            ? @i2c_select($sla + 1) == 0 { @eperr() return }
            ram imut $v: u8 = @i2c_rx(0)
            @i2c_stop()
            ? @i2c_rx_status() != 0x58 { @eperr() return }
            @putm(MSG_0X)
            @put_hex($v)
            @nl()
        }
        * -> { @eperr() }
    }
}
