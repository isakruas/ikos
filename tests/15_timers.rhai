// ikOS timer, comparator and external-interrupt built-ins.
//
// The disk (tests/disks/timers.txt) declares two PWM outputs (OC1A on PD5,
// OC2 on PD7), INT0 counting falling edges on PD2 and the analog comparator
// counting rising edges. The emulator drives the OC pins from the timers, so
// the duty is measured by sampling PIND. An extension image (tests/ikd/dim.s)
// sets a duty through `sys pwm`.

build("boot.ik");
load_device("tests/devices/disk_timers.rhai");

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

// Cycles, out of 65536 (four PWM periods), with PIND bit `bit` high, in
// units of 64 cycles (one PWM count): 0..1024.
fn duty(bit) {
    wait(16384);                 // a new OCR takes effect at the next BOTTOM
    let h = 0;
    let c0 = cycles();
    let c = c0;
    while c - c0 < 65536 {
        let high = pin(0x30, bit);
        step(1);
        let c2 = cycles();
        if high { h += c2 - c; }
        c = c2;
    }
    h / 64
}

// Run for `n` CPU cycles (step() counts instructions).
fn wait(n) {
    let c0 = cycles();
    while cycles() - c0 < n { step(1); }
}

fn near(name, got, want, tol) {
    let ok = got >= want - tol && got <= want + tol;
    if !ok { log(name + ": got " + got.to_string() + ", want " + want.to_string() + " +- " + tol.to_string()); }
    check(name, ok);
}

check("kernel reaches the shell prompt", step_until_uart("$ ", 120000000));
let devs = body_of(cmd("dev"));
check("pwm devices are class out", devs.contains("led pwm out 0\n") && devs.contains("led2 pwm out 2\n"));
check("xint and acmp are class val", devs.contains("btn xint val 0 2\n") && devs.contains("cmp acmp val 3\n"));

// ===== pwm =================================================================
out_is("a fresh pwm output is off", cmd("io led rd"), "0");
check("and its pin is low", duty(5) == 0);
out_is("duty 64", cmd("io led wr 64"), "");
near("PD5 is high 65/256 of the time", duty(5), 260, 8);
out_is("rd returns the duty", cmd("io led rd"), "64");
out_is("duty 255", cmd("io led wr 255"), "");
check("holds the pin high", duty(5) >= 1023);
out_is("duty 192 on OC2", cmd("io led2 wr 192"), "");
near("PD7 is high 193/256 of the time", duty(7), 772, 8);
out_is("duty out of range", cmd("io led wr 256"), "!15");
out_is("gpio cannot drive a pwm pin", cmd("io gpio wr 29 1"), "!16");
out_is("pwm has no ctl", cmd("io led ctl 0"), "!14");
out_is("set from a script variable", cmd("set d 128"), "");
out_is("io takes the variable", cmd("io led wr $d"), "");
near("PD5 at half duty", duty(5), 516, 8);

// ===== xint ================================================================
out_is("free a device slot (the table holds 8)", cmd("dev rm led2"), "");
set_pin(0x30, 2, true);
step(10000);
for i in 0..3 {
    set_pin(0x30, 2, false);
    step(2000);
    set_pin(0x30, 2, true);
    step(2000);
}
out_is("three falling edges on INT0", cmd("io btn rd"), "3");
out_is("ctl 0 reads and clears", cmd("io btn ctl 0"), "3");
out_is("cleared", cmd("io btn rd"), "0");
uart_clear();
uart_send("io btn ctl 1 200");
uart_byte(13);
step(400000);
check("ctl 1 waits for an edge", !uart_text().contains("$ "));
set_pin(0x30, 2, false);
check("an edge ends the wait", step_until_uart("$ ", 20000000));
out_is("... with the new count", uart_text(), "1");
set_pin(0x30, 2, true);
out_is("no edge within 3 ticks", cmd("io btn ctl 1 3"), "!12");
out_is("INT2 shares PB2 with the comparator's AIN0", cmd("dev add b2 xint 2 3"), "E5");
out_is("a line the part does not have", cmd("dev add b3 xint 3"), "E5");

// ===== acmp ================================================================
set_ain(0, 600);
set_ain(1, 400);
step(1000);
out_is("the first rising edge was counted", cmd("io cmp ctl 0"), "1");
out_is("AIN0 > AIN1", cmd("io cmp rd"), "1");
set_ain(0, 300);
step(1000);
out_is("AIN0 < AIN1", cmd("io cmp rd"), "0");
out_is("a falling edge is not counted", cmd("io cmp ctl 0"), "0");
set_ain(0, 700);
step(1000);
set_ain(0, 100);
step(1000);
set_ain(0, 900);
step(1000);
out_is("two rising edges", cmd("io cmp ctl 0"), "2");
out_is("AIN0/AIN1 pins are held", cmd("io gpio wr 10 1"), "!16");
out_is("drop the comparator", cmd("dev rm cmp"), "");
out_is("INT2 takes only edges 2 and 3", cmd("dev add b2 xint 2 1"), "E6 15");
out_is("INT2 on rising edges", cmd("dev add b2 xint 2 3"), "");
set_pin(0x36, 2, false);
wait(1000);
set_pin(0x36, 2, true);
wait(1000);
out_is("one rising edge on PB2", cmd("io b2 rd"), "1");
out_is("drop it", cmd("dev rm b2"), "");

// ===== cnt =================================================================
out_is("cnt needs Timer1 whole: conflict with pwm 0", cmd("dev add per cnt 1"), "E5");
out_is("drop the Timer1 pwm", cmd("dev rm led"), "");
out_is("period measurement on ICP1", cmd("dev add per cnt 1"), "");
out_is("no period before two edges", cmd("io per rd"), "0");
set_pin(0x30, 6, false);
step(1000);
for i in 0..3 {
    set_pin(0x30, 6, true);
    wait(4000);
    set_pin(0x30, 6, false);
    wait(4000);
}
near("8000 cycles = 1000 us between rising edges", parse_int(body_of(cmd("io per rd"))), 1000, 4);
out_is("pwm 1 shares Timer1 with cnt", cmd("dev add led3 pwm 1"), "E5");
out_is("one counter at a time", cmd("dev add t cnt 0"), "E5");
out_is("drop the period counter", cmd("dev rm per"), "");
out_is("edge counter on T1", cmd("dev add t cnt 0"), "");
set_pin(0x36, 1, false);
step(1000);
for i in 0..5 {
    set_pin(0x36, 1, true);
    step(1000);
    set_pin(0x36, 1, false);
    step(1000);
}
out_is("five rising edges on T1", cmd("io t rd"), "5");
out_is("ctl 0 clears the count", cmd("io t ctl 0"), "");
out_is("cleared", cmd("io t rd"), "0");

// ===== extension drivers reach pwm =========================================
// tests/ikd/dim.s: `wr v` calls sys pwm on the channel given as its n1.
out_is("an extension device on channel 0", cmd("dev add dim dim 0"), "");
out_is("no pwm device serves channel 0 yet", cmd("io dim wr 32"), "!6");
out_is("pwm 0 is free again", cmd("dev rm t"), "");
out_is("declare it again", cmd("dev add led pwm 0"), "");
out_is("the extension sets its duty", cmd("io dim wr 32"), "");
out_is("pwm reads it back", cmd("io led rd"), "32");
near("PD5 is high 33/256 of the time", duty(5), 132, 8);

// ===== watchdog ============================================================
check("the watchdog runs at 2.1 s (WDTCR = WDE | WDP2..0)", peek(0x41) == 0x0F);
step(40000000);
check("5 s of idle shell without a watchdog reset", watchdog_resets() == 0);
out_is("still answering", cmd("say ok"), "ok");
