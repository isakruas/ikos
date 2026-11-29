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
# Built-in driver `uart` (class chr): the on-chip USART.
#
#   init       param = baud rate (0 = 9600). 8N1.
#   rd         the next received byte, or 0xFFFF when none is waiting
#   wr a       send byte a (waits for the transmit buffer)
#   ctl 0      1 if a received byte is waiting, else 0
#   ctl 1 b    change the baud rate to b
#   ctl 2      discard every received byte that is waiting
#
# The part has one USART, so only one `uart` device can be declared (the
# second one fails with a resource conflict, POST E5).

# UBRR for a baud rate at 8 MHz (config.ik): F_CPU / (16 * baud) - 1, computed
# as 62500 / (baud / 8) - 1 so it stays within 16 bits. Rates below 1200 or
# above 62500 are refused (0).
@uart_ubrr($baud: u16) -> u16 {
    ? $baud == 0 { return UART_UBRR }
    ? $baud < 1200 { return 0 }
    ? $baud > 62500 { return 0 }
    ram imut $q: u16 = 62500 / ($baud / 8)
    ? $q == 0 { return 0 }
    return $q - 1
}

@uart_op($op: u8, $a: u16, $b: u16, $par: u16) -> u16 {
    switch $op {
        DOP_INIT -> {
            ram imut $u: u16 = @uart_ubrr($par)
            ? $u == 0 { @dev_fail(E_ARG) return 0 }
            @uart_init($u)
        }
        DOP_RD -> {
            ? @uart_available() == 1 { return @dev_result(@uart_receive()) }
            return @dev_result(0xFFFF)
        }
        DOP_WR -> { @uart_send($a & 0xFF) }
        DOP_CTL -> {
            ? $a == 0 { return @dev_result(@uart_available()) }
            ? $a == 1 {
                ram imut $u2: u16 = @uart_ubrr($b)
                ? $u2 == 0 { @dev_fail(E_ARG) return 0 }
                @uart_init($u2)
                return 0
            }
            ? $a == 2 {
                loop * {
                    ? @uart_available() == 0 { return 0 }
                    @uart_receive()
                }
            }
            @dev_fail(E_NOOP)
        }
    }
    return 0
}
