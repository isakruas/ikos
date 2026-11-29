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
target atmega32

import std/uart
import std/conv
import std/eeprom
import std/twi
import std/wdt
import std/crc
import config
import kernel/memory
import arch/cpu
import arch/timer
import kernel/names
import kernel/dev
import drivers/serial
import drivers/uart
import drivers/i2c
import drivers/at24
import drivers/ee
import drivers/gpio
import drivers/adc
import drivers/spi
import drivers/pwm
import drivers/cnt
import drivers/acmp
import drivers/xint
import drivers/hw
import kernel/sched
import kernel/syscall
import fs/block
import fs/mount
import fs/treefs
import kernel/driver
import kernel/post
import shell/script
import shell/commands
import shell/devcmds
import shell/shell

@main {
    # Disable the watchdog FIRST. The bootloader/fuses can leave it running and
    # the sim doesn't model it, so it only resets in a loop on real silicon.
    # WDE is forced while WDRF is set, so clear the WDT reset flag first
    # (%WDT_STATUS_REG = MCUCSR on classic AVR), then disable via the std helper.
    %WDT_STATUS_REG & 0xF7 -> %WDT_STATUS_REG
    @wdt_disable()
    # P1: kernel. The setup area says where the boot disk is and how fast the
    # POST line runs; the USART is set up raw for that line only, until
    # /etc/boot binds a console (kernel/post.ik).
    @setup_load()
    @uart_init($post_ubrr)
    @sched_init()
    @timer_init()
    # Process 0 runs the rest of the boot (P2..P7) and then the shell, so
    # drivers may sleep and yield while they start.
    @proc_start(0, &@init_main)
    # Arm the watchdog as a hang recovery net (~2 s). It is kicked once per
    # scheduler iteration (@scheduler), so cooperative scheduling keeps it happy;
    # if a process ever locks up without yielding, control never returns to the
    # scheduler, the watchdog is not kicked, and the chip resets itself.
    @wdt_enable(0x07)
    @sei()
    @scheduler()
}
