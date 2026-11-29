<!-- Copyright (C) 2026 The ikOS Authors. SPDX-License-Identifier: GPL-3.0-or-later -->

# ikOS

A small multitasking kernel written in the **ik** language for 8-bit AVR. The
kernel schedules processes, protects memory and stacks, and keeps a table of
devices; every access to hardware, the console included, goes through a device
driver.

- **Built-in drivers** cover the peripherals inside the microcontroller: UART,
  I2C, SPI, GPIO, ADC, PWM, Timer1 counter and input capture, analog
  comparator, external interrupts and the on-chip EEPROM.
- **Extension drivers** cover chips outside it (LM75, PCF8574, MPU6050, 24C02,
  HD44780, SSD1306, ST7789, MAX7219, 74HC595, 7-segment). Each is a bytecode
  image in `/drv` on the boot disk, run in a checked interpreter, so a new
  chip needs no kernel rebuild.
- **Boot**: a power-on self test finds the boot disk (a 24Cxx on I2C), reads
  `/etc/boot`, starts the declared devices and binds the console. A missing
  disk, driver or chip stops the boot with a `POST E<n>` line.
- An interactive shell with a small scripting language and a hierarchical
  filesystem; device values can drive scripts (`set t io temp rd`).

Meet **Iki**, the ikOS mascot — an ant. Ants are tiny yet accomplish great
feats by working together: no ant is in charge, each does its part and yields to
the colony. That is ikOS — a kernel small enough for 32 KB where processes are
scheduled cooperatively, each yielding the CPU to the others so the whole system
does real work.

```
       \   /
      (o o)
   ==(=======)==
      / | | \
```

Targets `atmega32` (default) and `atmega328p`, selected at the top of `boot.ik`.
`kernel/memory.ik` has an SRAM map per target and `arch/timer.ik` a Timer0 block
per target; the built-in drivers carry a pin table per target. The test suite
runs on the ATmega32.

## Build & run

```sh
git submodule update --init --recursive
make toolchain        # build the ik8b compiler in the submodule (once, after clone)
make build            # compile to build/boot.hex
make run              # compile and simulate
make test             # run the Rhai test suite (tests/*.rhai) via the IDE runner
make drivers          # assemble drivers/ikd/*.s into images + install scripts
make disks            # build the boot disk (build/disk.bin, build/disk.rhai)
```

Run from this directory so the `import` paths resolve. In the IDE, load
`build/disk.rhai` on the breadboard as the boot disk. Drive the shell over the
UART at **9600 baud**; `dev` lists the devices and `drv` the drivers.

## Documentation

The full manual (user guide, kernel internals, command reference) is a Sphinx
project under [`docs/`](docs/) — build it with `cd docs && make html`.

## Layout

```
boot.ik              entry: setup, scheduler, process 0 runs POST then the shell
config.ik            tunables (process count, baud)
arch/cpu.ik          critical sections, context switch + stack bootstrap
arch/timer.ik        Timer0 tick driving uptime/sleep
kernel/memory.ik     SRAM map (per target)
kernel/sched.ik      process table + scheduler
kernel/syscall.ik    yield / sleep / exit
kernel/dev.ik        device table, operations, locks, errors
kernel/post.ik       setup area, POST, /etc/boot
kernel/driver.ik     extension drivers: image cache and bytecode interpreter
kernel/names.ik      name tables (commands, drivers, classes)
drivers/*.ik         built-in drivers (uart i2c spi gpio adc pwm cnt acmp xint
                     ee at24), hw.ik (resources and pins), serial.ik (console)
drivers/ikd/*.s      extension driver sources (+ assembled .ikd and install .sh)
fs/block.ik          block layer over blk devices
fs/mount.ik          mount table (a directory shows another device)
fs/treefs.ik         hierarchical filesystem
shell/shell.ik       line editor + REPL
shell/script.ik      variables, arithmetic, if/repeat
shell/commands.ik    command interpreter + script runner
shell/devcmds.ik     dev, con, setup
disk/                the default boot disk (/etc/boot and its manifest)
tests/               Rhai test suite, test disks and device models
tools/ikdasm.py      extension driver assembler
tools/mkdisk.py      boot disk builder
tools/check_sram.py  build check: compiler statics stay below the kernel state
```

## License

ikOS is free software, licensed under the **GNU General Public License v3.0 or
later** (GPL-3.0-or-later). See [LICENSE](LICENSE) for the full text.
