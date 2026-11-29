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
# Boot: setup, power-on self test (POST) and the device configuration.
#
# The kernel knows one thing before it reads any configuration: where the boot
# disk is (a 24Cxx EEPROM on the TWI bus, address in the setup area of the
# on-chip EEPROM, 0x50 by default). Everything else comes from /etc/boot on
# that disk:
#
#   dev <name> <driver> [<bus>] [n1] [n2] [n3] [opt]
#                     declare a device. <driver> is a built-in (uart i2c spi
#                     gpio adc pwm cnt acmp xint ee at24) or an extension image
#                     /drv/<driver>. <bus> names an earlier bus device. On an
#                     i2c bus n1 is the chip address in hex; otherwise numbers
#                     are decimal. uart, i2c and spi take n1 as their parameter
#                     (baud rate, SCL kHz, clock divider); other drivers take
#                     n1 as the address and n2 (+ n3 * 256) as the parameter.
#                     `opt`: a failed init leaves the device off instead of
#                     stopping the boot.
#   con <dev>         the shell's console (a chr device)
#   fs <dev>          the root filesystem (a blk device; default: the boot disk)
#   run <path>        a script run before the shell prompt
#   # ...             comment
#
# POST stages, and the code printed when one fails (the system then halts):
#   P1 kernel, setup, POST line           (no failure)
#   P2 boot disk answers on the bus       E1
#   P3 boot disk holds a volume           E2
#   P4/P5 /etc/boot read, devices up      E3 bad line, E4 driver missing,
#                                         E5 resource conflict, E6 init failed
#   P6 root filesystem and console bound  E7
# The line reads "POST E<n> <line> [<device> [<error>]]" and goes out of the
# USART at the setup baud rate, the one output that needs no configuration.

# Setup area: the last 16 bytes of the on-chip EEPROM (drivers/ee.ik).
const SETUP:      u16 = 0x03F0
const SETUP_MAG:  u8  = 0xA5   # [0] magic
                               # [1] boot disk address (7-bit)
                               # [2..3] POST line UBRR
                               # [4] result of the last boot (0 = ok, else E<n>)

ram mut $boot_dev:  u8  = BOOTDEV  # boot disk device once the table exists
ram mut $con_dev:   u8  = NODEV    # console device
ram mut $post_ubrr: u16 = UART_UBRR
ram mut $cfg_con:   u8  = NODEV
ram mut $cfg_fs:    u8  = NODEV
ram mut $cfg_name:  u16 = 0        # name token of the failing `dev` line
ram mut $cfg_ecode: u8  = 0        # driver error of a failed init (E6)

@setup_load() {
    ? @eeprom_read(SETUP) != SETUP_MAG { return }
    @eeprom_read(SETUP + 1) & 0x7F -> $boot_sla
    ram imut $lo: u16 = @eeprom_read(SETUP + 2)
    ram imut $hi: u16 = @eeprom_read(SETUP + 3)
    $lo + ($hi * 256) -> $post_ubrr
}
@setup_save($last: u8) {
    @_ee_put(SETUP, SETUP_MAG)
    @_ee_put(SETUP + 1, $boot_sla)
    @_ee_put(SETUP + 2, $post_ubrr & 0xFF)
    @_ee_put(SETUP + 3, ($post_ubrr / 256) & 0xFF)
    @_ee_put(SETUP + 4, $last)
}
# Write only bytes that change (EEPROM endurance).
@_ee_put($a: u16, $v: u8) {
    ? @eeprom_read($a) != $v { @eeprom_write($a, $v) }
}

# Print the POST failure line, record it and stop.
@post_fail($code: u8, $line: u16) {
    0 -> $dev_quiet
    NODEV -> $con_dev
    @nl()
    @nt_put(NT_KW, KW_POST)
    @put_u16($code)
    @putc(32)
    @put_u16($line)
    ? $code >= 4 { ? $code <= 6 { ? $cfg_name != 0 {
        @putc(32)
        @puts($cfg_name)
        ? $code == 6 {
            @putc(32)
            @put_u16($cfg_ecode)
        }
    } } }
    @nl()
    @setup_save($code)
    @eeprom_read(SETUP)          # waits for the last setup byte to be programmed
    @wdt_disable()
    @irq_disable()
    loop * { }
}

# --- configuration ---------------------------------------------------------
# Number token: hex when $hex is 1, otherwise decimal. 0xFFFF if malformed.
@_cfg_num($t: u16, $hex: u8) -> u16 {
    ram ptr u8 $p = $t
    ram mut $v: u16 = 0
    loop 0..6 -> $i {
        ram imut $c: u8 = *($p + $i)
        ? $c == 0 {
            ? $i == 0 { return 0xFFFF }
            return $v
        }
        ram mut $dg: u8 = @_hexdig($c)
        ? $hex == 0 { ? $dg > 9 { return 0xFFFF } }
        ? $dg == 16 { return 0xFFFF }
        ? $hex == 1 { $v * 16 + $dg -> $v } : { $v * 10 + $dg -> $v }
    }
    return 0xFFFF
}

# Free table entry, or NODEV.
@_dev_free() -> u8 {
    loop 0..DEV_MAX -> $d {
        ? $dev_drv[$d] == 0 { return $d & 0xFF }
    }
    return NODEV
}

# Declare and start a device from "<name> <driver> ..." at $arg. Returns 0,
# or the POST code of the failure (3..6); $cfg_name / $cfg_ecode say more.
@cfg_dev($arg: u16) -> u8 {
    0 -> $cfg_name
    ? $arg == 0 { return 3 }
    ram imut $dn: u16 = @_split($arg)
    ? $dn == 0 { return 3 }
    $arg -> $cfg_name
    ram ptr u8 $nm = $arg
    ram mut $nl: u16 = 0
    loop 0..8 -> $i { ? *($nm + $i) == 0 { 8 -> $i } : { $nl + 1 -> $nl } }
    ? $nl > DEV_NAMEL { return 3 }
    ? @dev_find($nm) != NODEV { return 3 }
    ram imut $d: u8 = @_dev_free()
    ? $d == NODEV { return 3 }
    ram mut $t: u16 = @_split($dn)
    ram mut $id: u8 = @nt_find(NT_DRV, $dn)
    ram mut $src: u16 = 0
    ? $id == 0xFF {
        @drv_lookup($boot_dev, $dn) -> $src
        ? $src == 0xFFFF { return 4 }
        D_EXT -> $id
    } : { $id + 1 -> $id }
    ram mut $bus: u8 = NODEV
    ram mut $addr: u16 = 0
    ram mut $par: u16 = 0
    ram mut $fl: u8 = 0
    ram mut $nn: u8 = 0
    ram mut $parfirst: u8 = 0
    ? $id == D_UART { 1 -> $parfirst }
    ? $id == D_I2C { 1 -> $parfirst }
    ? $id == D_SPI { 1 -> $parfirst }
    loop 0..8 -> $k {
        ? $t == 0 { 8 -> $k } : {
            ram imut $next: u16 = @_split($t)
            ram ptr u8 $tp = $t
            ? @nt_is(NT_KW, KW_OPT, $tp) == 1 { $fl | DF_OPT -> $fl } : {
                ram imut $b: u8 = @dev_find($tp)
                ? $b != NODEV {
                    ? $k != 0 { return 3 }
                    ? $dev_cls[$b] != C_BUS { return 3 }
                    $b -> $bus
                } : {
                    ram mut $hex: u8 = 0
                    ? $bus != NODEV { ? $dev_drv[$bus] == D_I2C { ? $nn == 0 { 1 -> $hex } } }
                    ram imut $v: u16 = @_cfg_num($t, $hex)
                    ? $v == 0xFFFF { return 3 }
                    ? $parfirst == 1 { ? $nn == 0 { 1 -> $nn } }
                    switch $nn {
                        0 -> { $v -> $addr }
                        1 -> { $v -> $par }
                        2 -> { $par + (($v & 0xFF) * 256) -> $par }
                        * -> { return 3 }
                    }
                    ? $nn == 0 { ? $v > 255 { return 3 } }
                    $nn + 1 -> $nn
                }
            }
            $next -> $t
        }
    }
    ? $id == D_AT24 {
        ? $bus == NODEV { return 3 }
        ? $dev_drv[$bus] != D_I2C { return 3 }
    }
    ? $bus != NODEV {
        loop 0..DEV_MAX -> $o {
            ? $dev_drv[$o] != 0 { ? $dev_bus[$o] == $bus { ? $dev_addr[$o] == $addr { return 5 } } }
        }
    }
    loop 0..DEV_NAMEL -> $j {
        ram mut $c: u8 = 0
        ? $j < $nl { *($nm + $j) -> $c }
        $c -> $dev_name[($d * DEV_NAMEL) + $j]
    }
    loop 0..DEV_DATA -> $j { 0 -> $dev_data[($d * DEV_DATA) + $j] }
    $id -> $dev_drv[$d]
    $bus -> $dev_bus[$d]
    ($addr & 0xFF) -> $dev_addr[$d]
    $par -> $dev_par[$d]
    $src -> $dev_src[$d]
    ? $id == D_EXT { @fs_volid(@loc_dev($src)) -> $dev_vol[$d] }
    $fl -> $dev_flags[$d]
    0 -> $dev_lock[$d]
    C_VAL -> $dev_cls[$d]
    ? $id != D_EXT {
        @drv_class($id) -> $dev_cls[$d]
        ? @dev_claim($d) != 0 {
            0 -> $dev_drv[$d]
            return 5
        }
    }
    @dev_clear()
    @dev_op($d, DOP_INIT, 0, 0)
    ram imut $e: u8 = @dev_err()
    @dev_clear()
    ? $e != 0 {
        ? ($fl & DF_OPT) != 0 {
            $fl | DF_OFF -> $dev_flags[$d]
            return 0
        }
        $e -> $cfg_ecode
        ? $id != D_EXT { @dev_unclaim($d) }
        0 -> $dev_drv[$d]
        ? $e == E_LOAD { return 4 }
        return 6
    }
    return 0
}

# One line of /etc/boot (NUL-terminated at $line). Returns 0 or a POST code.
@_cfg_line($line: u16) -> u8 {
    ram ptr u8 $p = $line
    ? *$p == 0 { return 0 }
    ? *$p == 35 { return 0 }               # '#'
    ram imut $arg: u16 = @_split($line)
    ram imut $kw: u8 = @nt_find(NT_CFG, $p)
    ? $kw == 0 { return @cfg_dev($arg) }
    ? $arg == 0 { return 3 }
    ? $kw == 3 {                           # run <path>
        @_copy($arg, REPEAT_RUN)
        return 0
    }
    ram ptr u8 $ap = $arg
    ram imut $d: u8 = @dev_find($ap)
    ? $d == NODEV { return 7 }
    switch $kw {
        1 -> {
            ? $dev_cls[$d] != C_CHR { return 7 }
            $d -> $cfg_con
        }
        2 -> {
            ? $dev_cls[$d] != C_BLK { return 7 }
            $d -> $cfg_fs
        }
        * -> { return 3 }
    }
    return 0
}

# Read /etc/boot from the boot disk and apply it line by line. Returns the
# failing line number in $cfg_line with the POST code, or 0.
ram mut $cfg_line: u16 = 0
@_cfg_read() -> u8 {
    0 -> $cfg_line
    @nt_name(NT_KW, KW_ETC)
    ram imut $etc: u16 = @fs_child(BOOTDEV, 0)
    ? $etc == 0xFFFF { return 3 }
    @nt_name(NT_KW, KW_BOOT)
    ram imut $f: u16 = @fs_child(BOOTDEV, $etc)
    ? $f == 0xFFFF { return 3 }
    ? @fs_type(BOOTDEV, $f) != FS_FILE { return 3 }
    ram imut $len: u16 = @fs_len(BOOTDEV, $f)
    ram ptr u8 $sb = SCRATCH
    ram mut $j: u16 = 0
    1 -> $cfg_line
    loop 0..($len + 1) -> $k {
        ram mut $c: u8 = 10
        ? $k < $len { @fs_data_byte(BOOTDEV, $f, $k) -> $c }
        ? @dev_err() != 0 { return 2 }
        ? $c == 10 {
            0 -> *($sb + $j)
            ram imut $rc: u8 = @_cfg_line(SCRATCH)
            ? $rc != 0 { return $rc }
            0 -> $j
            $cfg_line + 1 -> $cfg_line
        } : {
            ? $c != 13 {
                ? $j >= 78 { return 3 }
                $c -> *($sb + $j)
                $j + 1 -> $j
            }
        }
    }
    0 -> $cfg_line
    return 0
}

# Device index of the boot disk in the table (at24 at the boot address).
@_boot_disk() -> u8 {
    loop 0..DEV_MAX -> $d {
        ? $dev_drv[$d] == D_AT24 { ? $dev_addr[$d] == $boot_sla { return $d & 0xFF } }
    }
    return NODEV
}

# Process 0 starts here: P2..P7, then the shell.
@init_main() {
    @sei()
    # P2: the boot disk answers.
    @i2c_init()
    @dev_clear()
    ? @dev_op(BOOTDEV, DOP_CTL, 0, 0) != 1 { @post_fail(1, 0) }
    # P3: it holds a volume.
    ? @fs_ok(BOOTDEV) == 0 { @post_fail(2, 0) }
    # P4, P5: the configuration and its devices.
    ram ptr u8 $rr = REPEAT_RUN
    0 -> *$rr
    ram imut $rc: u8 = @_cfg_read()
    ? $rc != 0 { @post_fail($rc, $cfg_line) }
    # P6: root filesystem, boot disk and console.
    ram mut $bd: u8 = @_boot_disk()
    ? $bd == NODEV { @post_fail(7, 0) }
    ram mut $root: u8 = $cfg_fs
    ? $root == NODEV { $bd -> $root }
    ? $cfg_con == NODEV { @post_fail(7, 0) }
    ? $root != 0 {
        @dev_swap(0, $root)
        ? $bd == 0 { $root -> $bd } : { ? $bd == $root { 0 -> $bd } }
        ? $cfg_con == 0 { $root -> $cfg_con } : { ? $cfg_con == $root { 0 -> $cfg_con } }
    }
    @drv_rebase($bd)
    $bd -> $boot_dev
    ? @fs_ok(0) == 0 { @post_fail(2, 0) }
    $cfg_con -> $con_dev
    # P7: running.
    @setup_save(0)
    @putm(MSG_BANNER)
    ? *$rr != 0 {
        @dev_clear()
        @cmd_run(REPEAT_RUN)
        @cmd_report()
    }
    @shell_main()
}
