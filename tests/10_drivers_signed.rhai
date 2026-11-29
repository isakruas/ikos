// ikOS extension drivers: signed readings.
//
// Boots the extension-driver disk (tests/disks/ext.txt) against a sensor model
// that reads -5.5 C (tests/devices/lm75_cold.rhai). The lm75 image carries the
// signed flag, so io prints its result as a signed number and a script
// variable holds the two's-complement value.

build("boot.ik");
load_device("tests/devices/disk_ext.rhai");
load_device("tests/devices/lm75_cold.rhai");
load_device("pcf8574");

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

check("kernel reaches the shell prompt", step_until_uart("$ ", 120000000));
out_is("negative temperature in tenths of a degree", cmd("io temp rd"), "-55");
out_is("result into a variable", cmd("set t io temp rd"), "");
out_is("the variable holds the 16-bit two's complement", cmd("say $t"), "65481");
