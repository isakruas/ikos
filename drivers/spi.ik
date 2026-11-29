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
# Built-in driver `spi` (class bus): the SPI master, mode 0, MSB first.
#
#   init       param = clock divider 4, 16 (default), 64 or 128
#   rd a       exchange byte a and return the byte received
#   wr a       send byte a
#
# Chip selects are ordinary GPIO pins driven by the chip's driver. SS is held
# as an output so the peripheral cannot drop into slave mode. A transfer that
# does not complete fails with E_BUS.

? target == atmega32 {
    const %SPCR_R: u8 = 0x2D
    const %SPSR_R: u8 = 0x2E
    const %SPDR_R: u8 = 0x2F
}
? target == atmega328p {
    const %SPCR_R: u8 = 0x4C
    const %SPSR_R: u8 = 0x4D
    const %SPDR_R: u8 = 0x4E
}
const SPI_WAIT: u16 = 2000

ram mut $spi_on: u8 = 0

# Exchange one byte; sets $spi_tmo on a timeout.
ram mut $spi_tmo: u8 = 0
@spi_xfer($v: u8) -> u8 {
    0 -> $spi_tmo
    $v -> %SPDR_R
    loop 0..SPI_WAIT -> $i {
        ? (%SPSR_R & 0x80) != 0 { return %SPDR_R }
    }
    1 -> $spi_tmo
    return 0
}

@spi_op($op: u8, $a: u16, $par: u16) -> u16 {
    ? $op == DOP_INIT {
        ram mut $spr: u8 = 1
        switch $par {
            4   -> { 0 -> $spr }
            64  -> { 2 -> $spr }
            128 -> { 3 -> $spr }
        }
        ? $par != 0 { ? $par != 4 { ? $par != 16 { ? $par != 64 { ? $par != 128 {
            @dev_fail(E_ARG)
            return 0
        } } } } }
        @pin_write(PIN_SS, 1)
        @pin_mode(PIN_MOSI, 2)
        @pin_mode(PIN_SCK, 2)
        0x50 | $spr -> %SPCR_R      # SPE | MSTR | SPR1..0
        1 -> $spi_on
        return 0
    }
    ? $op == DOP_CTL { @dev_fail(E_NOOP) return 0 }
    ram imut $r: u8 = @spi_xfer($a & 0xFF)
    ? $spi_tmo == 1 { @dev_fail(E_BUS) return 0 }
    ? $op == DOP_RD { return @dev_result($r) }
    return 0
}
