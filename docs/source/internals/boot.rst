=============
Boot and POST
=============

``boot.ik`` is the entry point. ``@main`` brings up only what the kernel needs
before it reads any configuration, then starts process 0, which runs the
power-on self test (POST) in ``kernel/post.ik`` and becomes the shell.

.. code-block:: text

   @main {
       %WDT_STATUS_REG & 0xF7 -> %WDT_STATUS_REG   # clear the WDT reset flag
       @wdt_disable()
       @setup_load()                    # P1: boot disk address, POST UBRR
       @uart_init($post_ubrr)           # raw USART for the POST line
       @sched_init()
       @timer_init()
       @proc_start(0, &@init_main)      # P2..P7 run in process 0
       @wdt_enable(0x07)                # ~2 s hang-recovery watchdog
       @sei()
       @scheduler()                     # never returns
   }

The rest of the boot runs as process 0 so drivers can sleep and yield while
they start (a 24Cxx write cycle, an LCD power-on delay).

POST stages
===========

===== ============================================================ ==========
Stage Check                                                        Failure
===== ============================================================ ==========
P1    kernel, setup area, POST line                                —
P2    the boot disk acknowledges its address on the TWI bus        E1
P3    the boot disk holds a volume                                 E2
P4/P5 ``/etc/boot`` parses and every device starts                 E3..E6
P6    the root filesystem and the console are bound                E7
P7    the result is saved, the banner printed, the ``run`` script  —
      runs and the shell starts
===== ============================================================ ==========

P4/P5 read ``/etc/boot`` line by line. Each ``dev`` line names a built-in
driver or an image ``/drv/<name>`` on the boot disk (E4 if neither), claims the
peripheral, pins and bus address (E5 on a conflict) and runs ``init`` (E6 with the driver's error, unless the line ends with
``opt``). A malformed line, a name already in use or a full table is E3.

``@post_fail`` prints ``POST E<n> <line> [<device> [<error>]]`` straight to
the USART at the setup baud rate, saves the code in the setup area, waits for
the EEPROM write to finish, disables the watchdog and interrupts and halts. The
system does not start with a partial configuration.

The setup area
==============

The last 16 bytes of the on-chip EEPROM (``0x3F0``..``0x3FF``) belong to the
kernel and are not reachable through the ``ee`` device:

====== ==============================================================
Byte   Contents
====== ==============================================================
0      magic ``0xA5`` (otherwise the defaults are used)
1      boot disk I2C address (default ``0x50``)
2..3   UBRR of the POST line (default 51, 9600 baud at 8 MHz)
4      result of the last boot: 0, or the POST code
====== ==============================================================

``setup``, ``setup boot <hex>`` and ``setup ubrr <n>`` show and change it.

Swapping the boot disk
======================

Each volume carries an identifier. Extension devices record the identifier of
the disk their image was found on, and a resident image is checked against it
before every operation. After the EEPROM is replaced such a device reports
error 17 instead of running code from the previous disk, until it is declared
again (``dev rm`` and ``dev add``, or a reset that reads the new disk's
``/etc/boot``). On the same disk, an image whose file was rewritten is read
again on its next use.

Per-target timer
================

``arch/timer.ik`` has a ``? target == ...`` block per device that programs
Timer0 in CTC mode with a 1024 prescaler and enables the compare-match
interrupt, which advances the tick counter used by ``up`` and ``slp``.
