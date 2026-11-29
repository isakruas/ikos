// ikOS power-on self test.
//
// The kernel needs a boot disk with a volume and a valid /etc/boot. When a
// stage fails it prints "POST E<n> <line> [<device> [<error>]]" on the USART,
// records the code in the setup area (internal EEPROM 0x3F4) and halts. The
// setup area (0x3F0: magic A5, boot disk address, POST UBRR, last result)
// selects which disk boots, so each scenario below attaches a disk at its own
// address (tests/disks/post_*.txt) and points the setup area at it.

fn cmd(line) {
    uart_clear();
    uart_send(line);
    uart_byte(13);
    step_until_uart("$ ", 80000000);
    uart_text()
}

fn body_of(raw) {
    let lines = raw.split("\n");
    let n = lines.len();
    if n <= 2 { return ""; }
    let out = "";
    for i in 1..(n - 1) {
        if i > 1 { out += "\n"; }
        out += lines[i];
    }
    out
}

fn out_is(name, raw, s) {
    let b = body_of(raw);
    if b != s { log(name + ": got `" + b + "`, want `" + s + "`"); }
    check(name, b == s);
}

// Boot from the disk at `addr` and return the POST line (or "" on timeout).
fn post(addr) {
    eeprom_write(0x3F1, addr);
    reset();
    step_until_uart("POST", 120000000);
    step_until_uart("\n", 2000000);
    step(200000);                                 // let the setup area be written
    let t = uart_text();
    let i = t.index_of("POST");
    if i < 0 { return ""; }
    let s = t.sub_string(i);
    s.trim();
    s
}

fn post_is(name, addr, want) {
    let got = post(addr);
    if got != want { log(name + ": got `" + got + "`, want `" + want + "`"); }
    check(name, got == want);
}

// ===== E1: nothing answers at the boot address =============================
build("boot.ik");
check("no disk: E1", step_until_uart("POST E1 0", 120000000));
step(200000);
check("the result is recorded", eeprom_read(0x3F4) == 1);
check("the setup area was initialized", eeprom_read(0x3F0) == 0xA5 && eeprom_read(0x3F1) == 0x50);
uart_clear();
uart_send("say hi");
uart_byte(13);
step(4000000);
check("a halted system does not answer", !uart_text().contains("hi"));

// ===== E2..E7 ==============================================================
load_device("at24c256");                          // blank 0x50: no volume
post_is("blank disk: E2", 0x50, "POST E2 0");
check("E2 is recorded", eeprom_read(0x3F4) == 2);
load_device("tests/devices/disk_post_e3.rhai");   // 0x51: malformed address
post_is("bad line in /etc/boot: E3 and its line", 0x51, "POST E3 3");
load_device("tests/devices/disk_post_e4.rhai");   // 0x52: driver lm99
post_is("missing driver: E4, line and device", 0x52, "POST E4 4 s");
load_device("tests/devices/disk_post_e5.rhai");   // 0x53: lm75 on the disk's address
post_is("address conflict: E5", 0x53, "POST E5 4 a");
load_device("tests/devices/disk_post_e6.rhai");   // 0x54: lm75 absent
post_is("device init failed: E6 with the driver's error", 0x54, "POST E6 4 temp 11");
check("E6 is recorded", eeprom_read(0x3F4) == 6);
load_device("tests/devices/disk_post_e7.rhai");   // 0x55: console on i2c0
post_is("console on a non-chr device: E7", 0x55, "POST E7 4");

// ===== a good disk at a non-default address ===============================
load_device("tests/devices/disk_post_ok.rhai");   // 0x56, runs etc/rc
eeprom_write(0x3F1, 0x56);
reset();
check("boots from the address in the setup area", step_until_uart("$ ", 120000000));
check("the boot script ran", uart_text().contains("rc ran"));
step(200000);
check("success is recorded", eeprom_read(0x3F4) == 0);
out_is("setup shows the boot disk and the last result", cmd("setup"), "boot 56 ubrr 51 last 0");
out_is("change the boot disk", cmd("setup boot 54"), "");
check("written to the setup area", eeprom_read(0x3F1) == 0x54);
check("a bad address is refused", body_of(cmd("setup boot 80")).contains("?"));
out_is("the boot disk is the root device", cmd("cat etc/rc"), "say rc ran\n");
reset();
check("the next boot follows the setup area", step_until_uart("POST E6 4 temp 11", 120000000));
