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
# Device commands: dev, con, setup.

# Print the driver name of device $d.
@_dev_drvname($d: u8) {
    ram imut $id: u8 = $dev_drv[$d]
    ? $id != D_EXT {
        @nt_put(NT_DRV, $id - 1)
        return
    }
    ram imut $src: u16 = $dev_src[$d]
    @_pname(@loc_dev($src), @loc_node($src))
}

# dev                      list the devices: name, driver, class, then the bus
#                          and address and the parameter where set, and "off"
#                          for an optional device that did not start
# dev add <name> <driver> [<bus>] [n1] [n2] [n3] [opt]
#                          declare and start a device, as a `dev` line of
#                          /etc/boot; prints E<n> (the POST code) on failure
# dev rm <name>            remove a device nothing else depends on
@cmd_dev($arg: u16) {
    ? $arg == 0 {
        loop 0..DEV_MAX -> $d {
            ? $dev_drv[$d] != 0 {
                @dev_putname($d)
                @putc(32)
                @_dev_drvname($d)
                @putc(32)
                @nt_put(NT_CLS, $dev_cls[$d] - 1)
                ram imut $b: u8 = $dev_bus[$d]
                ? $b != NODEV {
                    @putc(32)
                    @dev_putname($b)
                    @putc(32)
                    @put_hex($dev_addr[$d])
                } : {
                    # n1 is shown when set, when n2 follows it, and always for
                    # the drivers whose n1 picks a channel, mode or line.
                    ram mut $show: u8 = 0
                    ? $dev_addr[$d] != 0 { 1 -> $show }
                    ? $dev_par[$d] != 0 { ? $dev_drv[$d] >= D_PWM { 1 -> $show } }
                    ? $dev_drv[$d] >= D_PWM { ? $dev_drv[$d] <= D_XINT { 1 -> $show } }
                    ? $show == 1 {
                        @putc(32)
                        @put_u16($dev_addr[$d])
                    }
                }
                ? $dev_par[$d] != 0 {
                    @putc(32)
                    @put_u16($dev_par[$d])
                }
                ? ($dev_flags[$d] & DF_OFF) != 0 {
                    @putc(32)
                    @nt_put(NT_KW, KW_OFF)
                }
                @nl()
            }
        }
        return
    }
    ram imut $rest: u16 = @_split($arg)
    ram ptr u8 $sub = $arg
    ? @nt_is(NT_KW, KW_ADD, $sub) == 1 {
        ram imut $rc: u8 = @cfg_dev($rest)
        ? $rc != 0 {
            @putc(69)
            @put_u16($rc)
            ? $rc == 6 {
                @putc(32)
                @put_u16($cfg_ecode)
            }
            @nl()
        }
        return
    }
    ? @nt_is(NT_KW, KW_RM, $sub) == 1 {
        ? $rest == 0 { @eperr() return }
        ram ptr u8 $n = $rest
        ram imut $d: u8 = @dev_find($n)
        ? $d == NODEV { @eperr() return }
        ? $d == 0 { @eperr() return }
        ? $d == $con_dev { @eperr() return }
        ? $d == $boot_dev { @eperr() return }
        ? @mount_mp_of($d) != 0xFFFF { @eperr() return }
        loop 0..DEV_MAX -> $o {
            ? $dev_drv[$o] != 0 { ? $dev_bus[$o] == $d { @eperr() return } }
        }
        ? $dev_drv[$d] != D_EXT { @dev_unclaim($d) }
        0 -> $dev_drv[$d]
        return
    }
    @eperr()
}

# con          print the console device
# con <dev>    move the console to chr device <dev>
@cmd_con($arg: u16) {
    ? $arg == 0 {
        @dev_putname($con_dev)
        @nl()
        return
    }
    ram ptr u8 $n = $arg
    ram imut $d: u8 = @dev_find($n)
    ? $d == NODEV { @eperr() return }
    ? $dev_cls[$d] != C_CHR { @eperr() return }
    $d -> $con_dev
}

# setup             print the setup: boot disk address (hex), POST line UBRR
#                   and the result of the last boot (0 = ok, else E<n>)
# setup boot <hex>  set the boot disk address (takes effect at the next boot)
# setup ubrr <n>    set the POST line UBRR
@cmd_setup($arg: u16) {
    ram imut $last: u8 = @eeprom_read(SETUP + 4)
    ? $arg == 0 {
        @nt_put(NT_KW, KW_BOOT)
        @putc(32)
        @put_hex($boot_sla)
        @putc(32)
        @nt_put(NT_KW, KW_UBRR)
        @putc(32)
        @put_u16($post_ubrr)
        @putc(32)
        @nt_put(NT_KW, KW_LAST)
        @putc(32)
        @put_u16($last)
        @nl()
        return
    }
    ram imut $vp: u16 = @_split($arg)
    ? $vp == 0 { @eperr() return }
    ram ptr u8 $k = $arg
    ? @nt_is(NT_KW, KW_BOOT, $k) == 1 {
        ram imut $a: u16 = @_cfg_num($vp, 1)
        ? $a > 0x7F { @eperr() return }
        ($a & 0x7F) -> $boot_sla
    } : {
        ? @nt_is(NT_KW, KW_UBRR, $k) == 0 { @eperr() return }
        ram imut $u: u16 = @_cfg_num($vp, 0)
        ? $u > 4095 { @eperr() return }
        $u -> $post_ubrr
    }
    @setup_save($last)
}
