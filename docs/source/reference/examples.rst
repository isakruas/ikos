========
Examples
========

Worked shell sessions and integration recipes. Lines starting with the prompt
``/$`` are what you type; the lines under them are what the kernel prints.

Shell basics
============

Filesystem
----------

.. code-block:: text

   /$ mkd logs
   /$ say hello >> logs/a
   /$ cat logs/a
   hello
   /$ ls
   /
   `-- logs/
       `-- a
   /$ cp logs/a logs            # (cp/mv take a target directory)
   /$ rm logs/*                 # wipe the directory's contents, keep logs/
   /$ rm logs                   # remove the now-empty directory

Variables, arithmetic and conditionals
---------------------------------------

.. code-block:: text

   /$ set x 5
   /$ set y $x + 3 * 2          # left-to-right, no precedence -> (5+3)*2 = 16
   /$ say $y
   16
   /$ if $y gt 10 say big
   big
   /$ rep 3 say hi
   hi
   hi
   hi

GPIO from the shell
===================

Pins are numbered ``port * 8 + bit`` (PB0 = 8, PD6 = 30).

.. code-block:: text

   /$ io gpio ctl 2 8    # PB0 = output
   /$ io gpio wr 8 1     # PB0 high
   /$ io gpio ctl 3 8    # toggle it
   /$ io gpio ctl 1 18   # PC2 = input with pull-up
   /$ io gpio rd 18      # 1 while released
   1

Reading an analog input
=======================

.. code-block:: text

   /$ io adc0 rd 1       # one conversion on channel 1
   700

A sensor driving an output
==========================

An LM75 at ``0x48`` and a PCF8574 at ``0x20`` on ``i2c0``; both drivers are on
the default disk.

.. code-block:: text

   /$ dev add temp lm75 i2c0 48
   /$ dev add out pcf8574 i2c0 20
   /$ io temp rd
   305
   /$ say set t io temp rd       > hot
   /$ say if \$t gt 300 io out wr 1 >> hot
   /$ run hot

``\$t`` keeps the ``$`` in the file so the variable is read when the script
runs, not when it is written. Put the two ``dev`` lines in ``/etc/boot`` to have
the devices at every boot.

Startup customisation
=====================

``/etc/boot`` can end with ``run <path>``, a script that runs before the first
prompt. Because the disk is non-volatile, edits persist across resets:

.. code-block:: text

   /$ say say booted >> /etc/rc
   /$ say run etc/rc >> /etc/boot
   /$ cat /etc/rc
   say booted

Use it to set pins, start background jobs, mount a volume or print a banner.

Blinking an LED in the background
=================================

A script runs once, top to bottom, but it can **re-launch itself** as a
background process, and ``slp`` yields the CPU so the shell stays responsive.
That gives a continuous blinker on **PB0**.

``/blink`` (one blink, then re-launch itself)::

   /$ say io gpio wr 8 1 >> /blink
   /$ say slp 20         >> /blink
   /$ say io gpio wr 8 0 >> /blink
   /$ say slp 20         >> /blink
   /$ say run /blink &   >> /blink

``/etc/rc`` (make PB0 an output, launch the blinker in the background)::

   /$ say io gpio ctl 2 8 >> /etc/rc
   /$ say run /blink &    >> /etc/rc

``slp 20`` is ~20 ticks (~0.25 s at the default 8 MHz / prescaler-1024 timer).
To stop, ``kill`` its pid (``ps``) or re-create ``/blink`` without the trailing
``run /blink &``.

.. note::

   The ``&`` is what makes ``run /blink`` background. Without it the boot would
   block forever inside the blinker and the shell would never appear.

Displays
========

.. code-block:: text

   /$ dev add lcd hd44780 i2c0 27
   /$ say Hello >@lcd            # row 1, then the newline moves to row 2
   /$ io lcd ctl 0               # clear
   /$ dev add tft st7789 spi0 9 11
   /$ io tft ctl 2 3             # cell column 2, row 3
   /$ io tft wr 0xF800           # fill it red

Serial buses
============

.. code-block:: text

   /$ io spi0 rd 0x41      # SPI exchange of 0x41
   66
   /$ io i2c0 ctl 0 0x48   # does a chip answer at 0x48?
   1
   /$ io i2c0 rd 0x48      # one byte from it
   25
