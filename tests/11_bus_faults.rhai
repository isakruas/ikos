// ikOS bus-fault tests.
//
// The built-in drivers check every bus step (ACK, status, timeout). This bench
// (tests/disks/faults.txt) boots from a good disk at 0x50 and declares a
// second AT24C256 at 0x51 whose upper array NACKs writes, plus an optional
// LM75 and PCF8574 that are absent. Each failure must be reported as
// `!io <dev> <code>` or `!<code>` without corrupting state or hanging.

build("boot.ik");
load_device("tests/devices/disk_faults.rhai");
load_device("tests/devices/at24c256_bad.rhai");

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
let devs = body_of(cmd("dev"));
check("the absent sensor is off", devs.contains("temp lm75 val i2c0 48 off"));
check("the absent expander is off", devs.contains("out pcf8574 out i2c0 20 off"));

// ===== storage failures reach the shell =====================================
out_is("formatting writes only the node table, which works", cmd("fmt disk1"), "");
out_is("mountpoint", cmd("mkd ext"), "");
out_is("mount the second disk", cmd("mnt disk1 ext"), "");
out_is("directory (node table only)", cmd("mkd ext/drv"), "");
out_is("a file whose data hits the failed array reports the device",
       cmd("say hello > ext/f"), "!io disk1 13");
out_is("the failed append left the file empty", cmd("cat ext/f"), "");
out_is("the error does not stick to the next command", cmd("ls ext"), "/\n|-- drv/\n`-- f");
out_is("writing an image reports the device", cmd("hex ext/drv/x 494B44"), "!io disk1 13");
out_is("a raw write to the failed array is a NACK", cmd("io disk1 wr 0x0400 7"), "!13");
out_is("a raw write below it works", cmd("io disk1 wr 0x0010 7"), "");
out_is("and reads back", cmd("io disk1 rd 0x0010"), "7");
out_is("the root volume is unaffected", cmd("say ok > g"), "");
out_is("root file readable", cmd("cat g"), "ok\n");

// ===== extension drivers on a bus without their chips =======================
out_is("lm75 absent: NACK", cmd("io temp rd"), "!13");
out_is("pcf8574 absent: NACK", cmd("io out wr 0xFF"), "!13");
out_is("raw read from an absent chip", cmd("io i2c0 rd 0x48"), "!13");
out_is("declaring an absent chip fails its init", cmd("dev add t2 lm75 i2c0 49"), "E6 11");
out_is("the failed device was not kept", cmd("io t2 rd"), "?");
out_is("the bus is free after the faults", cmd("io i2c0 ctl 0 0x50"), "1");
out_is("shell still works", cmd("say alive"), "alive");
