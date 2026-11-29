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
# Dispatch of the pin-class and remaining bus built-ins (see @dev_op).
@dev_op2($d: u8, $op: u8, $a: u16, $b: u16) -> u16 {
    switch $dev_drv[$d] {
        D_GPIO -> { return @gpio_op($op, $a, $b) }
        D_ADC  -> { return @adc_op($op, $a) }
        D_SPI  -> { return @spi_op($op, $a, $dev_par[$d]) }
    }
    @dev_fail(E_NOOP)
    return 0
}

# Peripherals a built-in device claims (R_*), and its pins.
const R_USART: u8 = 0x01
const R_TWI:   u8 = 0x02
const R_SPI:   u8 = 0x04
const R_ADC:   u8 = 0x08
const R_EE:    u8 = 0x10
const R_GPIO:  u8 = 0x20
const R_T1:    u8 = 0x40
const R_T2:    u8 = 0x80

@_res_of($id: u8) -> u8 {
    switch $id {
        D_UART -> { return R_USART }
        D_I2C  -> { return R_TWI }
        D_SPI  -> { return R_SPI }
        D_ADC  -> { return R_ADC }
        D_EE   -> { return R_EE }
        D_GPIO -> { return R_GPIO }
    }
    return 0
}

# Claim the peripheral and pins of built-in device $d. Returns 0 or E_RES.
@dev_claim($d: u8) -> u8 {
    ram imut $id: u8 = $dev_drv[$d]
    ram imut $r: u8 = @_res_of($id)
    ? ($res_used & $r) != 0 { return E_RES }
    ram mut $ok: u8 = 1
    switch $id {
        D_UART -> { @pin_claim(PIN_UART, 2) -> $ok }
        D_I2C  -> { @pin_claim(PIN_I2C, 2) -> $ok }
        D_SPI  -> { @pin_claim(PIN_SS, 4) -> $ok }
    }
    ? $ok == 0 { return E_RES }
    $res_used | $r -> $res_used
    return 0
}

# Give back what @dev_claim took (an optional device that failed, `dev rm`).
@dev_unclaim($d: u8) {
    ram imut $id: u8 = $dev_drv[$d]
    $res_used & ~@_res_of($id) -> $res_used
    switch $id {
        D_UART -> { @pin_free(PIN_UART, 2) }
        D_I2C  -> { @pin_free(PIN_I2C, 2) }
        D_SPI  -> { @pin_free(PIN_SS, 4) }
    }
}
