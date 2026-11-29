// ikOS without the external EEPROM.
//
// Nothing answers at 0x50. Commands that need the volume must fail cleanly
// and quickly, and the driver loader must fall back to the root volume
// without reporting a storage error.

fn cmd(line) {
    uart_clear();
    uart_send(line);
    uart_byte(13);
    step_until_uart("$ ", 20000000);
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

build("boot.ik");
check("kernel reaches the shell prompt", step_until_uart("$ ", 40000000));

out_is("mountpoint", cmd("mkd ext"), "");
out_is("mounting the missing volume errors", cmd("mnt 2 ext"), "?");
out_is("nothing was mounted", cmd("ls ext"), "ext/");
out_is("formatting the missing volume errors", cmd("fmt 2"), "?");
out_is("a missing driver is just not found", cmd("io lm75 r"), "?");
out_is("drv ld likewise", cmd("drv ld lm75"), "?");
out_is("raw I2C read NACK", cmd("i2c r 50"), "?");
out_is("raw I2C write NACK", cmd("i2c w 50 00"), "?");
out_is("shell still works", cmd("say alive"), "alive");
