===================
Devices and drivers
===================

Every access to hardware goes through a **device**: a named instance of a
**driver**, declared with the bus, address and parameter it uses. The kernel
itself only schedules processes, protects memory and stacks, keeps the device
table and runs the extension-driver interpreter; the console, the filesystem
and the shell reach the chip only through devices.

There are two kinds of driver:

* **Built-in drivers** cover the peripherals inside the microcontroller (the
  USART, TWI, SPI, GPIO ports, ADC, timers, analog comparator, external
  interrupts and on-chip EEPROM). They are compiled into the kernel.
* **Extension drivers** cover chips outside it (sensors, displays, memories,
  expanders). Each one is a small bytecode image stored as ``/drv/<name>`` on
  the boot disk and loaded when a device that uses it is first accessed. Adding
  a chip means copying a file to the disk; the kernel is not rebuilt.

Both kinds answer the same four operations: ``init``, ``rd``, ``wr`` and
``ctl``.

Declaring devices: ``/etc/boot``
================================

The kernel knows one thing before it reads any configuration: the I2C address
of the boot disk, a 24Cxx EEPROM on the TWI bus (``0x50`` unless the setup area
says otherwise, see `Setup`_). Everything else comes from ``/etc/boot`` on that
disk. The default disk (``disk/boot``) declares:

.. code-block:: text

   dev uart0 uart 9600
   dev i2c0 i2c
   dev disk0 at24 i2c0 50
   dev spi0 spi
   dev adc0 adc
   dev gpio gpio
   con uart0

``dev <name> <driver> [<bus>] [n1] [n2] [n3] [opt]``
   Declare a device. ``<name>`` has at most 6 characters. ``<driver>`` is a
   built-in name or an extension image ``/drv/<driver>``. ``<bus>`` names an
   earlier ``i2c`` or ``spi`` device. On an ``i2c`` bus ``n1`` is the chip
   address in hexadecimal; every other number is decimal. ``uart``, ``i2c``
   and ``spi`` take ``n1`` as their parameter (baud rate, SCL frequency in kHz,
   clock divider); other drivers take ``n1`` as the address and
   ``n2 + n3 * 256`` as the parameter. With ``opt`` a device whose ``init``
   fails is kept but marked ``off`` instead of stopping the boot.

``con <dev>``
   The shell's console: a device of class ``chr``.

``fs <dev>``
   The root filesystem: a device of class ``blk`` (default: the boot disk).

``run <path>``
   A script to run before the shell prompt.

The table holds 8 devices. Lines are processed in order, so a bus must be
declared before the chips on it.

Classes
-------

Each device has a class that tells the kernel and the shell what it can be used
for:

======= ========================================================================
Class   Meaning
======= ========================================================================
``chr`` a byte stream (``rd`` the next byte, ``wr`` one byte); can be the console
        and a ``>@dev`` redirect target
``bus`` a bus other devices are declared on (``i2c``, ``spi``)
``pin`` pins or channels selected by the argument (``gpio``, ``adc``)
``blk`` byte-addressed storage; can hold a filesystem (``at24``, ``ee``)
``val`` a value read with ``rd`` (sensors, counters)
``out`` an output set with ``wr`` (``pwm``)
======= ========================================================================

Power-on self test (POST)
=========================

The boot is a sequence of checks. If one fails the kernel prints a single line
on the USART, at the baud rate stored in the setup area, records the code and
halts; nothing else runs.

.. code-block:: text

   POST E<n> <line> [<device> [<error>]]

==== ====================================================================
Code Failure
==== ====================================================================
E1   the boot disk does not answer on the bus
E2   the boot disk holds no volume
E3   a bad line in ``/etc/boot`` (syntax, a name in use or unknown, table full)
E4   a ``dev`` line names a driver that is neither built in nor on the disk
E5   a resource conflict (a peripheral, pin or bus address already in use)
E6   a device's ``init`` failed; ``<error>`` is the driver's error code
E7   no console, or the console is not a ``chr`` device
==== ====================================================================

``<line>`` is the line number in ``/etc/boot``. For example ``POST E6 4 temp
11`` means that line 4 declared ``temp``, whose chip did not answer its
``init``. When every check passes, the result 0 is recorded and the shell
starts.

Setup
=====

The last 16 bytes of the on-chip EEPROM hold the setup: the boot disk address,
the UBRR value used for the POST line and the result of the last boot. The
``setup`` command shows and changes it:

.. code-block:: text

   /$ setup
   boot 50 ubrr 51 last 0
   /$ setup boot 56          # boot from the 24Cxx at 0x56 from the next reset

Built-in drivers
================

Pin numbers in arguments are ``port * 8 + bit`` with port A = 0 (PB3 = 11,
PD7 = 31). Pins in the table are for the ATmega32.

=========== ====== ============================= ================================================
Driver      Class  Declaration                   Operations
=========== ====== ============================= ================================================
``uart``    chr    ``dev u uart [baud]``         ``rd`` next byte (65535 if none), ``wr b``,
                                                 ``ctl 0`` bytes waiting, ``ctl 1 baud``,
                                                 ``ctl 2`` discard received bytes
``i2c``     bus    ``dev b i2c [kHz]``           ``rd a`` byte from chip ``a``, ``wr a b``,
                                                 ``ctl 0 a`` 1 if chip ``a`` acknowledges
``spi``     bus    ``dev s spi [div]``           ``rd b`` exchange, ``wr b`` send
``gpio``    pin    ``dev g gpio``                ``rd p``, ``wr p v``, ``ctl 0|1|2|3 p``: input,
                                                 input with pull-up, output, toggle
``adc``     pin    ``dev a adc``                 ``rd ch`` 0..1023
``pwm``     out    ``dev l pwm <ch>``            ``wr duty`` 0..255, ``rd``; ch 0 OC1A PD5,
                                                 1 OC1B PD4, 2 OC2 PD7
``cnt``     val    ``dev c cnt <mode>``          mode 0: ``rd`` rising edges on T1 (PB1),
                                                 ``ctl 0`` clears; mode 1: ``rd`` period on
                                                 ICP1 (PD6) in µs
``acmp``    val    ``dev k acmp [edges]``        ``rd`` 1 while AIN0 (PB2) > AIN1 (PB3),
                                                 ``ctl 0`` edges counted, then clear
``xint``    val    ``dev x xint <line> [edges]`` ``rd`` edges, ``ctl 0`` edges and clear,
                                                 ``ctl 1 t`` wait up to ``t`` ticks for an edge;
                                                 line 0 PD2, 1 PD3, 2 PB2
``ee``      blk    ``dev e ee``                  ``rd a``, ``wr a b`` on the first 1008 bytes
``at24``    blk    ``dev d at24 <bus> <addr>``   ``rd a``, ``wr a b``, ``ctl 0`` 1 if present
=========== ====== ============================= ================================================

Each built-in claims its peripheral and pins: a second ``uart``, a ``gpio``
write to the TWI pins or a ``pwm`` channel on a pin an extension holds is
refused with error 16. ``cnt`` takes Timer1 whole, so it excludes ``pwm``
channels 0 and 1. The ATmega328P uses other pins for the same functions (see
the comments in ``drivers/*.ik``).

Extension drivers
=================

The default disk carries these images in ``/drv``:

============ ====== ================================ =============================================
Image        Class  Declaration                      Operations
============ ====== ================================ =============================================
``lm75``     val    ``dev t lm75 i2c0 48``           ``rd`` temperature in tenths of °C (signed)
``pcf8574``  out    ``dev o pcf8574 i2c0 20``        ``rd`` pins, ``wr v`` port
``mpu6050``  val    ``dev m mpu6050 i2c0 68``        ``rd n``: 0..2 acceleration, 3 temperature,
                                                     4..6 rotation (raw, signed)
``24c02``    blk    ``dev r 24c02 i2c0 50``          ``rd a``, ``wr a v`` (0..255), waits out the
                                                     write cycle
``hd44780``  chr    ``dev l hd44780 i2c0 27``        ``wr c`` (10 = row 2), ``ctl 0`` clear,
                                                     ``ctl 1 p`` cursor to DDRAM address ``p``
``ssd1306``  out    ``dev s ssd1306 i2c0 3C``        ``ctl x p`` column and page, ``wr v`` eight
                                                     vertical pixels
``st7789``   out    ``dev t st7789 spi0 <dc> <cs>``  ``ctl col row`` 8×8 cell (0..29), ``wr c``
                                                     fill with RGB565 ``c``
``max7219``  out    ``dev m max7219 spi0 <load>``    ``ctl r v`` row ``r``, ``wr v`` every row
``hc595``    out    ``dev s hc595 spi0 <latch>``     ``wr v`` outputs, ``rd`` last value
``seg7``     out    ``dev d seg7 <pin>``             ``wr d`` hex digit, ``ctl 0 bits`` raw
                                                     segments (eight pins from ``<pin>``)
============ ====== ================================ =============================================

``drv`` lists the built-in drivers and the images on the boot disk, with their
size and a ``*`` when resident. An argument out of range ends the operation
with error 15; a chip that does not answer, with 11.

Using devices
=============

``io <dev> <op> [a] [b]`` runs an operation; ``op`` is ``init``, ``rd``,
``wr``, ``ctl``, ``lock`` or ``unlock`` (the first letter is enough). ``a`` and
``b`` are decimal expressions as in ``set``, or ``0x`` hexadecimal. A value the
operation returns is printed, signed for drivers that say so. An error prints
``!<code>``.

.. code-block:: text

   /$ dev add temp lm75 i2c0 48
   /$ io temp rd
   250
   /$ io gpio wr 30 1           # PD6 high
   /$ io i2c0 ctl 0 0x48        # is there a chip at 0x48?
   1
   /$ set t io temp rd          # the result into a variable
   /$ if $t gt 300 io out wr 1
   /$ say Hello >@lcd           # any output to a chr device

``dev`` lists the devices; ``dev add`` declares one at run time with the same
arguments as a ``dev`` line (a failure prints the POST code that line would
give at boot); ``dev rm`` removes one that nothing depends on, releasing its
peripheral and pins.

Sharing a device
----------------

``io <dev> lock`` reserves a device for the calling process until ``unlock``
(or until the process ends); other processes wait. The console UART is an
ordinary ``chr`` device, so a script can use it for something other than the
shell. ``tests/disks/devices.lb`` sends a byte through a loopback while holding
the UART:

.. code-block:: text

   io uart0 lock
   io uart0 ctl 2               # drop anything already received
   io uart0 wr 85
   slp 20
   set a io uart0 rd            # 85 from the loopback
   io uart0 ctl 2
   io uart0 unlock

Errors
------

===== ======================================================================
Code  Meaning
===== ======================================================================
1..10 an extension driver fault (:doc:`/internals/loadable`)
11    the chip reported an error or did not answer
12    bus timeout
13    the chip did not acknowledge
14    the driver has no such operation
15    argument out of range
16    the peripheral or pin is held by another device
17    the extension image is missing, invalid, or on another disk
===== ======================================================================

Writing an extension driver
===========================

A driver is written in a small stack-machine assembly and assembled on the
host with ``tools/ikdasm.py``. The bundled sources are in ``drivers/ikd``; this
is the read operation of ``pcf8574.s``:

.. code-block:: text

   .class out
   .data 1

   .op init setup
   .op rd read
   .op wr write
   .op ctl pin

   read:
       lit 1
       call select             ; START and SLA+R, both checked
       sys rxn                 ; [v]
       sys stop
       end                     ; [v] is the result

Each statement is a label (``name:``), a directive or one instruction; ``;``
starts a comment. Operands are expressions over numbers, ``'c'`` characters and
``.equ`` names with ``+ - * / & |`` and parentheses.

``.op init|rd|wr|ctl <label>``
   Entry point of an operation.

``.data <n>``
   Private data bytes per device (0..8), used with ``ld`` / ``st``.

``.class chr|bus|pin|blk|val|out``
   The class of the devices the driver serves (default ``val``).

``.signed``
   Results are printed signed.

``.equ <name> <expr>``
   Named constant.

``.byte <expr>, ...``
   Constant bytes in the code, read with ``ldc <label>``.

A driver reaches hardware only through system calls to the built-in drivers
(``sys start``/``tx``/``rxa``/``rxn``/``stop`` for I2C, ``sys spi``, ``sys
pin``/``setp``/``mode``/``claim`` for GPIO, ``sys adc``, ``sys pwm``), and
reads its own declaration with ``sys addr`` and ``sys par``. ``sys fail`` ends
an operation with error 11 and ``sys badarg`` with error 15. The instruction
set and the system calls are listed in :doc:`/internals/loadable`.

Installing
----------

.. code-block:: text

   make drivers                      # every drivers/ikd/*.s and tests/ikd/*.s
   python3 tools/ikdasm.py drivers/ikd/lm75.s

For ``drivers/ikd/lm75.s`` the assembler writes ``lm75.ikd`` (the image) and
``lm75.sh``, a list of ``hex`` commands that recreate it on the target. The
file name (at most 8 characters) is the driver name. Run the script from the
root of the boot disk, or add the image to a disk manifest (``disk/default.txt``)
and rebuild the disk with ``make disks``. ``hex`` appends, so remove an old
image with ``rm`` first. ``make check-drivers`` fails if a committed image or
install script is out of date.

An image is read again on its next use when its file changes. Each volume has
an identifier, and after the boot disk is replaced a device whose image was
found on the previous disk reports error 17 instead of running stale code,
until it is declared again.
