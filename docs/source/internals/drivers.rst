===============
Device registry
===============

``kernel/dev.ik`` keeps the device table. A device is a named instance of a
driver with the bus, address and parameter it was declared with in
``/etc/boot`` (:doc:`boot`). The console, the filesystem, the shell and
extension drivers reach hardware only through it.

The table
=========

``DEV_MAX`` (8) entries, each with:

=============== ===============================================================
Field           Contents
=============== ===============================================================
``$dev_name``   name, up to ``DEV_NAMEL`` (6) bytes
``$dev_drv``    driver id: a built-in (``D_UART`` .. ``D_AT24``) or ``D_EXT``
``$dev_cls``    class: ``chr bus pin blk val out``
``$dev_bus``    index of the bus device it sits on, or none
``$dev_addr``   address or first number (I2C address, channel, pin, line)
``$dev_par``    parameter (baud rate, SCL kHz, divider, second pin, ...)
``$dev_flags``  ``opt`` and ``off``
``$dev_lock``   owner pid + 1 while locked, else 0
``$dev_src``    extension devices: location of the image file
``$dev_vol``    extension devices: volume identifier of the disk it was on
``$dev_data``   ``DEV_DATA`` (8) private bytes for the driver
=============== ===============================================================

The root filesystem device is entry 0 once ``/etc/boot`` has been read; the boot
disk is ``$boot_dev``. Before the table exists the boot disk is
reached as ``BOOTDEV`` with the address from the setup area.

Operations
==========

``@dev_op($d, $op, $a, $b)`` runs ``init``, ``rd``, ``wr``, ``ctl``, ``lock``
or ``unlock`` on device ``$d``. It waits while another live process holds the
device's lock, then calls the built-in driver through a function pointer
(``@uart_dop``, ``@i2c_dop``, ...) or, for ``D_EXT``, the interpreter
(:doc:`loadable`). Each driver function gets its own frame, so an operation
saves only the registers that driver uses.

A driver returns a value with ``@dev_result`` and reports an error with
``@dev_fail``. The first error of a command is kept for the calling process;
later operations on the failed device in the same command return at once
instead of retrying a dead chip. The shell prints the error after the command
(``!<code>``). Console output does not record errors, so a failing console
cannot fail a command.

====== ======== =================================================================
Code   Name     Meaning
====== ======== =================================================================
11     E_DEV    the driver reported a device error
12     E_BUS    bus timeout
13     E_NACK   the chip did not acknowledge
14     E_NOOP   the driver has no such operation
15     E_ARG    argument out of range
16     E_RES    resource (peripheral, pin) held by another device
17     E_LOAD   extension image missing, invalid or on another volume
====== ======== =================================================================

Resources
=========

``drivers/hw.ik`` maps each built-in device to the peripheral it takes
(``$res_used``: USART, TWI, SPI, ADC, EEPROM, GPIO, Timer1 unit A and B,
Timer2, comparator, INT0..INT2) and the pins it holds. ``@dev_claim`` refuses a
device whose peripheral or pins are taken (POST E5, ``dev add`` E5);
``@dev_unclaim`` gives them back and stops the peripheral's interrupt when the
device is removed or its ``init`` fails.

``drivers/gpio.ik`` keeps two pin records. ``$pin_res`` has one bit per pin
held by a built-in device. ``$pin_own`` has 4 bits per pin naming the extension
device (index + 1) that claimed it with ``sys claim``. GPIO operations and pin
system calls refuse pins held by anyone else, and both records are released
with their device.

Locks
=====

``io <dev> lock`` stores the caller's pid in ``$dev_lock``; other processes
calling ``@dev_op`` on that device yield until it is unlocked. Locks held by a
process are released when it exits or is killed, and a lock whose owner no
longer exists is ignored. The console is an ordinary ``chr`` device, so a
script can lock the UART to use it for its own protocol.

Console
=======

``drivers/serial.ik`` owns console output. ``@putc`` is the single output
choke point: during redirection it appends to a file (``>``, ``>>``) or writes
to a device (``>@dev``); otherwise it writes to the console device bound by
``con``. Before a console is bound (during POST) bytes go straight to the
USART.

.. function:: @putc($c: u8)

   Emit one byte to the redirection target or the console device.

.. function:: @puts($s: str ram)

   Emit a NUL-terminated string with ``@putc``.

.. function:: @put_u16($v: u16)

   Print ``$v`` in decimal.

.. function:: @put_hex($v: u16)

   Print ``$v`` in upper-case hexadecimal, unpadded.

``@getc_ready`` reads the console device with ``rd`` and returns a byte when
one is waiting; the shell yields between polls.
