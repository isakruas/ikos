=================
Loadable drivers
=================

Peripheral drivers can live on the external EEPROM instead of in the kernel
image. The kernel loads a driver the first time a command uses it and keeps up
to two resident, replacing the least recently used one when a third is needed.
The format and the interpreter are described in
:doc:`/internals/loadable`.

Writing a driver
================

A driver is written in a small stack-machine assembly and assembled on the
host with ``tools/ikdasm.py``. This is the read op of the bundled LM75 driver
(``drivers/ikd/lm75.s``), trimmed:

.. code-block:: text

   .equ ADDR 0x48
   .op rd read

   read:
       sys start
       lit ADDR*2         ; SLA+W
       sys tx
       drop               ; TWI status
       lit 0              ; temperature register
       sys tx
       drop
       sys start          ; repeated start
       lit ADDR*2+1       ; SLA+R
       sys tx
       drop
       sys rxa            ; MSB
       sys rxn            ; LSB
       sys stop
       ...
       end

Each statement is a label (``name:``), a directive or one instruction; ``;`` or
``#`` starts a comment. Operands are expressions over numbers, ``'c'``
characters and ``.equ`` names with ``+ - * / & |`` and parentheses.

``.op init|rd|wr|ctl <label>``
   Entry point of an op. ``init`` runs once each time the driver is loaded.

``.data <n>``
   Number of per-driver data bytes (0..8) used with ``ld`` / ``st``.

``.equ <name> <expr>``
   Named constant.

Assembling and installing
=========================

.. code-block:: text

   make drivers                      # every drivers/ikd/*.s and tests/ikd/*.s
   python3 tools/ikdasm.py drivers/ikd/lm75.s

For ``drivers/ikd/lm75.s`` the assembler writes ``lm75.ikd`` (the image) and
``lm75.sh``, a list of ``hex`` commands that recreate the image on the target.
The file name (at most 8 characters) is the driver name. The script writes to
``drv/<name>`` relative to the working directory (``--dir`` changes this), so
install from the volume's mount point:

.. code-block:: text

   /$ mkd ext
   /$ mnt 2 ext
   /$ mkd ext/drv
   /$ cd ext
   /ext$ hex drv/lm75 494B44015B...      (each line of lm75.sh)
   /ext$ cd /

``hex`` appends, so remove an old image with ``rm`` before installing a new
version. ``make check-drivers`` (run by ``make test``) fails if a committed
image, install script or test block is out of date.

Using a driver
==============

.. code-block:: text

   /$ io lm75 r
   25.0
   /$ io pcf8574 w 0x5A
   /$ io pcf8574 c 0 1
   /$ io pcf8574 r
   91
   /$ drv
   0 lm75 127
   1 pcf8574 77

``io <name> <op> [a] [b]`` loads the driver if needed and runs op ``i``\ nit,
``r``\ d, ``w``\ r or ``c``\ tl with arguments ``a`` and ``b`` (decimal
expressions as in ``set``, or ``0x`` hex). A value the op leaves is printed in
decimal. ``drv ld`` / ``drv ul`` load and unload explicitly. A driver that
faults prints ``!<code>`` and the shell continues.

Bundled drivers
===============

``lm75``
   LM75 temperature sensor at I2C ``0x48``. ``r`` prints the temperature in
   0.5 °C steps (``25.0``, ``-5.5``); ``w <v>`` writes the configuration
   register.

``pcf8574``
   PCF8574 I/O expander at I2C ``0x20``. ``i`` drives all pins high, ``r``
   returns the pin levels, ``w <v>`` writes the port, ``c <bit> <level>``
   changes one pin using the last written value kept in the driver's data.
