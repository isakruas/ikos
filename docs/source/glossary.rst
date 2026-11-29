========
Glossary
========

.. glossary::

   block device
      A device of class ``blk``: byte-addressable storage a filesystem can live
      on. The boot disk (a 24Cxx on I2C, driver ``at24``) and the on-chip
      EEPROM (driver ``ee``).

   boot disk
      The 24Cxx EEPROM the kernel reads at reset. It holds ``/etc/boot`` and
      the extension drivers in ``/drv``; its address is in the setup area.

   built-in driver
      A driver compiled into the kernel for a peripheral inside the
      microcontroller (USART, TWI, SPI, GPIO, ADC, timers, comparator,
      external interrupts, on-chip EEPROM).

   device
      A named instance of a driver with its bus, address and parameter,
      declared in ``/etc/boot`` or with ``dev add``. All hardware access goes
      through a device.

   extension driver
      A bytecode image ``/drv/<name>`` on the boot disk for a chip outside the
      microcontroller, run by the kernel's interpreter. Adding one needs no
      kernel rebuild.

   POST
      The power-on self test: the checks the kernel runs at reset before it
      starts the shell. A failure prints ``POST E<n> ...`` and halts.

   cooperative scheduling
      A process keeps the CPU until it voluntarily yields (waits for input,
      sleeps, or exits). ikOS does not preempt running processes.

   location
      A packed 16-bit value ``device * 256 + node`` naming a filesystem node on
      a specific device. The working directory and the mount table store
      locations.

   mount
      Grafting one block device's directory tree onto a directory of another so
      paths can cross between devices.

   node
      A fixed-size filesystem record: a file or a directory. A device has a
      fixed number of nodes (8 on the on-chip EEPROM, 64 on a 24Cxx).

   process slot
      One of the ``NPROC`` (3) entries in the process table. The shell occupies
      one; background jobs take the others.

   redirection
      Sending a command's output to a file with ``>`` (overwrite) or ``>>``
      (append), or to a device with ``>@dev``, instead of to the console.

   tick
      One Timer0 compare-match interrupt. Ticks drive ``up`` and time-based
      sleeps; they do not preempt.

   yield
      A syscall that returns the CPU to the scheduler so another ready process
      can run.
