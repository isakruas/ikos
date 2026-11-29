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
# Device registry. Every access to hardware goes through a device: a named
# instance of a driver with the bus, address and parameter it was declared
# with in /etc/boot (kernel/post.ik). Built-in drivers are compiled into the
# kernel; extension drivers are bytecode images loaded from the boot disk
# (kernel/driver.ik). Both answer the same four operations:
#
#   init         prepare the device and check that the hardware answers
#   rd  a b      read a value (a byte, a sample, a block byte at address a)
#   wr  a b      write a value
#   ctl a b      device-specific control (a selects the function)
#
# An operation that fails records an error code for the calling process
# (@dev_fail); the first error of a command sticks, and further operations on
# the same device in that command return at once instead of retrying a dead
# chip. The shell reports the error after the command (shell/commands.ik).

const DEV_MAX:   u8  = 8       # devices in the table
const DEV_NAMEL: u16 = 6       # name bytes per device (no NUL when full)
const DEV_DATA:  u16 = 8       # private data bytes per device
const BOOTDEV:   u8  = 0xFE    # the boot disk before the table exists
const NODEV:     u8  = 0xFF

# Operations.
const DOP_INIT:   u8 = 0
const DOP_RD:     u8 = 1
const DOP_WR:     u8 = 2
const DOP_CTL:    u8 = 3
const DOP_LOCK:   u8 = 4
const DOP_UNLOCK: u8 = 5

# Built-in driver ids (index + 1 in the NT_DRV name table); D_EXT marks a
# device served by an extension image.
const D_UART: u8 = 1
const D_I2C:  u8 = 2
const D_SPI:  u8 = 3
const D_GPIO: u8 = 4
const D_ADC:  u8 = 5
const D_PWM:  u8 = 6
const D_CNT:  u8 = 7
const D_ACMP: u8 = 8
const D_XINT: u8 = 9
const D_EE:   u8 = 10
const D_AT24: u8 = 11
const D_EXT:  u8 = 0x80

# Classes (index + 1 in the NT_CLS name table).
const C_CHR: u8 = 1
const C_BUS: u8 = 2
const C_PIN: u8 = 3
const C_BLK: u8 = 4
const C_VAL: u8 = 5
const C_OUT: u8 = 6

# Error codes. 1..12 are the extension interpreter's faults (kernel/driver.ik).
const E_DEV:  u8 = 11          # the driver reported a device error
const E_BUS:  u8 = 12          # bus timeout
const E_NACK: u8 = 13          # the chip did not acknowledge
const E_NOOP: u8 = 14          # the driver has no such operation
const E_ARG:  u8 = 15          # argument out of range
const E_RES:  u8 = 16          # resource (pin, peripheral) held by another device
const E_LOAD: u8 = 17          # extension image missing or invalid

# Device flags.
const DF_SIGNED: u8 = 0x01     # rd/ctl results are signed
const DF_OPT:    u8 = 0x10     # declared `opt`: a failed init does not stop the boot
const DF_OFF:    u8 = 0x20     # optional device whose init failed

ram mut $dev_name:  u8[48]  = 0    # DEV_MAX * DEV_NAMEL
ram mut $dev_drv:   u8[8]   = 0    # driver id; 0 = free entry
ram mut $dev_bus:   u8[8]   = 0    # bus device, or NODEV
ram mut $dev_addr:  u8[8]   = 0    # bus address or first number
ram mut $dev_par:   u16[8]  = 0    # parameter
ram mut $dev_src:   u16[8]  = 0    # extension image location
ram mut $dev_vol:   u16[8]  = 0    # id of the volume holding that image
ram mut $dev_cls:   u8[8]   = 0    # class
ram mut $dev_flags: u8[8]   = 0
ram mut $dev_lock:  u8[8]   = 0    # owner pid + 1, or 0
ram mut $dev_data:  u8[64]  = 0    # DEV_MAX * DEV_DATA, private to the driver

ram mut $dev_e:     u8[3]   = 0    # per process: first error code of the command
ram mut $dev_ed:    u8[3]   = 0    # per process: the device that raised it
ram mut $dev_cur:   u8      = 0    # device of the running operation
ram mut $dev_res:   u8      = 0    # the running operation produced a value
ram mut $dev_quiet: u8      = 0    # do not record errors (console output)
ram mut $res_used:  u16     = 0    # R_* peripherals claimed by devices
ram mut $boot_sla:  u8      = 0x50 # boot disk address (kernel setup)

# --- errors ----------------------------------------------------------------
@dev_fail($code: u8) {
    ? $dev_quiet != 0 { return }
    ram imut $p: u8 = @getpid()
    ? $dev_e[$p] == 0 {
        $code -> $dev_e[$p]
        $dev_cur -> $dev_ed[$p]
    }
}
@dev_err() -> u8 { return $dev_e[@getpid()] }
@dev_errdev() -> u8 { return $dev_ed[@getpid()] }
@dev_clear() { 0 -> $dev_e[@getpid()] }
@_dev_failed($d: u8) -> u8 {
    ram imut $p: u8 = @getpid()
    ? $dev_e[$p] == 0 { return 0 }
    ? $dev_ed[$p] == $d { return 1 }
    return 0
}

# Mark the running operation as having produced $v and return it.
@dev_result($v: u16) -> u16 {
    1 -> $dev_res
    return $v
}
@dev_has_result() -> u8 { return $dev_res }

# --- table -----------------------------------------------------------------
# Device index of the NUL-terminated name at $s, or NODEV.
@dev_find($s: ptr ram u8) -> u8 {
    loop 0..DEV_MAX -> $d {
        ? $dev_drv[$d] != 0 {
            ram mut $eq: u8 = 1
            ram mut $end: u8 = 0
            loop 0..DEV_NAMEL -> $j {
                ? $end == 0 {
                    ram imut $c: u8 = *($s + $j)
                    ? $c != $dev_name[($d * DEV_NAMEL) + $j] { 0 -> $eq }
                    ? $c == 0 { 1 -> $end }
                }
            }
            ? $end == 0 { ? *($s + DEV_NAMEL) != 0 { 0 -> $eq } }
            ? $eq == 1 { return $d & 0xFF }
        }
    }
    return NODEV
}

@dev_putname($d: u8) {
    loop 0..DEV_NAMEL -> $j {
        ram imut $c: u8 = $dev_name[($d * DEV_NAMEL) + $j]
        ? $c == 0 { DEV_NAMEL -> $j } : { @putc($c) }
    }
}

@dev_used($d: u8) -> u8 {
    ? $d >= DEV_MAX { return 0 }
    ? $dev_drv[$d] == 0 { return 0 }
    return 1
}
@dev_class($d: u8) -> u8 {
    ? $d == BOOTDEV { return C_BLK }
    return $dev_cls[$d]
}
@dev_signed($d: u8) -> u8 { return $dev_flags[$d] & DF_SIGNED }
@dev_driver($d: u8) -> u8 {
    ? $d == BOOTDEV { return D_AT24 }
    return $dev_drv[$d]
}

# Class of built-in driver $id.
@drv_class($id: u8) -> u8 {
    switch $id {
        D_UART -> { return C_CHR }
        D_I2C  -> { return C_BUS }
        D_SPI  -> { return C_BUS }
        D_PWM  -> { return C_OUT }
        D_CNT  -> { return C_VAL }
        D_ACMP -> { return C_VAL }
        D_XINT -> { return C_VAL }
        D_EE   -> { return C_BLK }
        D_AT24 -> { return C_BLK }
    }
    return C_PIN
}

# Exchange table entries $x and $y, keeping bus references pointing at the
# same devices.
@dev_swap($x: u8, $y: u8) {
    @pin_ext_swap($x, $y)
    loop 0..DEV_NAMEL -> $j {
        ram imut $t: u8 = $dev_name[($x * DEV_NAMEL) + $j]
        $dev_name[($y * DEV_NAMEL) + $j] -> $dev_name[($x * DEV_NAMEL) + $j]
        $t -> $dev_name[($y * DEV_NAMEL) + $j]
    }
    loop 0..DEV_DATA -> $j {
        ram imut $t2: u8 = $dev_data[($x * DEV_DATA) + $j]
        $dev_data[($y * DEV_DATA) + $j] -> $dev_data[($x * DEV_DATA) + $j]
        $t2 -> $dev_data[($y * DEV_DATA) + $j]
    }
    ram mut $b: u8 = $dev_drv[$x]
    $dev_drv[$y] -> $dev_drv[$x]
    $b -> $dev_drv[$y]
    $dev_bus[$x] -> $b
    $dev_bus[$y] -> $dev_bus[$x]
    $b -> $dev_bus[$y]
    $dev_addr[$x] -> $b
    $dev_addr[$y] -> $dev_addr[$x]
    $b -> $dev_addr[$y]
    $dev_cls[$x] -> $b
    $dev_cls[$y] -> $dev_cls[$x]
    $b -> $dev_cls[$y]
    $dev_flags[$x] -> $b
    $dev_flags[$y] -> $dev_flags[$x]
    $b -> $dev_flags[$y]
    $dev_lock[$x] -> $b
    $dev_lock[$y] -> $dev_lock[$x]
    $b -> $dev_lock[$y]
    ram mut $w: u16 = $dev_par[$x]
    $dev_par[$y] -> $dev_par[$x]
    $w -> $dev_par[$y]
    $dev_src[$x] -> $w
    $dev_src[$y] -> $dev_src[$x]
    $w -> $dev_src[$y]
    $dev_vol[$x] -> $w
    $dev_vol[$y] -> $dev_vol[$x]
    $w -> $dev_vol[$y]
    loop 0..DEV_MAX -> $d {
        ? $dev_bus[$d] == $x { $y -> $dev_bus[$d] } : {
            ? $dev_bus[$d] == $y { $x -> $dev_bus[$d] }
        }
    }
}

# --- locks -----------------------------------------------------------------
# Wait while another live process holds device $d.
@_dev_wait($d: u8) {
    loop * {
        ram imut $o: u8 = $dev_lock[$d]
        ? $o == 0 { return }
        ? $o == @getpid() + 1 { return }
        ? @proc_state($o - 1) == ST_UNUSED {
            0 -> $dev_lock[$d]
            return
        }
        @sys_yield()
    }
}

# Release every lock held by process $pid (it exited or was killed).
@dev_unlock_pid($pid: u8) {
    loop 0..DEV_MAX -> $d {
        ? $dev_lock[$d] == $pid + 1 { 0 -> $dev_lock[$d] }
    }
}

# --- operations ------------------------------------------------------------
# Run operation $op on device $d. The value is meaningful when
# @dev_has_result() is 1; errors are recorded with @dev_fail.
@dev_op($d: u8, $op: u8, $a: u16, $b: u16) -> u16 {
    0 -> $dev_res
    $d -> $dev_cur
    ? $d == BOOTDEV { return @at24_op($boot_sla, $op, $a, $b) }
    ? @dev_used($d) == 0 { @dev_fail(E_ARG) return 0 }
    ? @_dev_failed($d) == 1 { return 0xFF }
    ? ($dev_flags[$d] & DF_OFF) != 0 { @dev_fail(E_NACK) return 0xFF }
    @_dev_wait($d)
    $d -> $dev_cur
    ? $op == DOP_LOCK {
        @getpid() + 1 -> $dev_lock[$d]
        return 0
    }
    ? $op == DOP_UNLOCK {
        0 -> $dev_lock[$d]
        return 0
    }
    # Drivers are called through a pointer so each keeps its own frame:
    # inlined here they would make every operation save every register.
    ram mut $f: fn(u8, u8, u16, u16) -> u16 = &@dev_op2
    switch $dev_drv[$d] {
        D_UART -> { &@uart_dop -> $f }
        D_I2C  -> { &@i2c_dop -> $f }
        D_AT24 -> { &@at24_dop -> $f }
        D_EE   -> { &@ee_dop -> $f }
        D_EXT  -> { &@ext_op -> $f }
    }
    return @$f($d, $op, $a, $b)
}

@uart_dop($d: u8, $op: u8, $a: u16, $b: u16) -> u16 { return @uart_op($op, $a, $b, $dev_par[$d]) }
@i2c_dop($d: u8, $op: u8, $a: u16, $b: u16) -> u16 { return @i2c_op($op, $a, $b, $dev_par[$d]) }
@at24_dop($d: u8, $op: u8, $a: u16, $b: u16) -> u16 { return @at24_op($dev_addr[$d], $op, $a, $b) }
@ee_dop($d: u8, $op: u8, $a: u16, $b: u16) -> u16 { return @ee_op($op, $a, $b) }
