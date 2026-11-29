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
# Built-in driver `ee` (class blk): the on-chip EEPROM. The last 16 bytes
# hold the kernel setup (kernel/post.ik) and are not reachable through the
# device.
#
#   rd a       byte at address a (a < EE_LIMIT)
#   wr a b     write byte b at address a

const EE_LIMIT: u16 = 0x03F0

@ee_op($op: u8, $a: u16, $b: u16) -> u16 {
    ? $op == DOP_RD {
        ? $a >= EE_LIMIT { @dev_fail(E_ARG) return 0xFF }
        return @dev_result(@eeprom_read($a))
    }
    ? $op == DOP_WR {
        ? $a >= EE_LIMIT { @dev_fail(E_ARG) return 0 }
        @eeprom_write($a, $b & 0xFF)
        return 0
    }
    ? $op == DOP_CTL { @dev_fail(E_NOOP) }
    return 0
}
