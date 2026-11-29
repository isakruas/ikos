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
# Block layer: the filesystem reads and writes bytes of a blk-class device
# (a 24Cxx on the TWI bus, the on-chip EEPROM) through the device registry.
# Failures are recorded per process by the driver (kernel/dev.ik) and reported
# by the shell after the command; a failed device answers 0xFF for the rest of
# the command.

# The filesystem calls the block drivers directly rather than through
# @dev_op: a disk read can happen inside a device operation (an extension's
# image is read from the boot disk), and a direct call keeps that nesting
# shallow on the process stack. Only the built-in block drivers carry
# filesystems.
@_blk_sla($dev: u8) -> u8 {
    ? $dev == BOOTDEV { return $boot_sla }
    return $dev_addr[$dev]
}

@blk_read($dev: u8, $addr: u16) -> u8 {
    $dev -> $dev_cur
    ? @_dev_failed($dev) == 1 { return 0xFF }
    ? @fs_slotted($dev) == 1 { return @at24_op(@_blk_sla($dev), DOP_RD, $addr, 0) & 0xFF }
    return @ee_op(DOP_RD, $addr, 0) & 0xFF
}

@blk_write($dev: u8, $addr: u16, $val: u8) {
    $dev -> $dev_cur
    ? @_dev_failed($dev) == 1 { return }
    ? @fs_slotted($dev) == 1 {
        @at24_op(@_blk_sla($dev), DOP_WR, $addr, $val)
        return
    }
    @ee_op(DOP_WR, $addr, $val)
}

# Volumes on a 24Cxx use the slotted layout (64 nodes, 256-byte files); the
# on-chip EEPROM uses the clustered layout (fs/treefs.ik).
@fs_slotted($dev: u8) -> u8 {
    ? @dev_driver($dev) == D_AT24 { return 1 }
    return 0
}
