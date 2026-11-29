// ikOS against every device model of the IDE (ikide assets/devices).
//
// Part 1 boots the default disk (disk/default.txt: uart0, i2c0, the boot disk,
// spi0, adc0, gpio and the ten extension drivers) with the other models on
// the breadboard, and drives each one through its driver with `dev add` /
// `io` / `dev rm`. The device table holds 8 entries and the disk declares 6,
// so each device is removed before the next is added. Part 2 boots
// tests/disks/devices.txt from 0x56, which leaves 0x50 to the 24C02 model,
// and runs the UART loopback through a script that holds the UART.
//
// Breadboard order (device_value / device_px / device_pin index):
//   0 boot disk        6 max7219  LOAD PB2     12 led        PD6
//   1 lm75             7 74hc595  latch PB0    13 rgb_led    PD5 PD4 PD7
//   2 pcf8574          8 st7789   DC PB1 CS PB3 14 push_button PD2
//   3 mpu6050          9 spi_echo              15 potentiometer ADC1
//   4 hd44780 (i2c)   10 7-segment PA0..PA7    16 joystick   PC2..PC7
//   5 ssd1306         11 led bar   PA0..PA7

build("boot.ik");
load_device("tests/devices/disk_default.rhai");
load_device("lm75");
load_device("pcf8574");
load_device("mpu6050");
load_device("hd44780_i2c");
load_device("ssd1306");
load_device("max7219", #{ load: "PB2" });
load_device("sn74hc595", #{ latch: "PB0" });
load_device("st7789", #{ dc: "PB1", cs: "PB3" });
load_device("spi_echo");
load_device("seven_segment", #{ a: "PA0", b: "PA1", c: "PA2", d: "PA3", e: "PA4", f: "PA5", g: "PA6", dp: "PA7" });
load_device("led_bar", #{ l0: "PA0", l1: "PA1", l2: "PA2", l3: "PA3", l4: "PA4", l5: "PA5", l6: "PA6", l7: "PA7" });
load_device("led", #{ anode: "PD6" });
load_device("rgb_led", #{ r: "PD5", g: "PD4", b: "PD7" });
load_device("push_button", #{ pin: "PD2" });
load_device("potentiometer", #{ wiper: "ADC1" });
load_device("joystick", #{ u: "PC2", d: "PC3", l: "PC4", r: "PC5", set: "PC6", rst: "PC7" });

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

fn no_err(name, raw) {
    let b = body_of(raw);
    let ok = !b.contains("?") && !b.contains("!") && !b.contains("E");
    if !ok { log(name + ": got `" + b + "`"); }
    check(name, ok);
}

fn same(name, got, want) {
    if got != want { log(name + ": got " + got.to_string() + ", want " + want.to_string()); }
    check(name, got == want);
}

// Run for `n` CPU cycles (step() counts instructions).
fn wait(n) {
    let c0 = cycles();
    while cycles() - c0 < n { step(1); }
}

// Levels device `i` saw on terminals `names`, as bits (first name = bit 0).
fn bits(i, names) {
    let v = 0;
    let k = 0;
    for n in names {
        if device_pin(i, n) == 1 { v += 1 << k; }
        k += 1;
    }
    v
}

let SEG = ["a", "b", "c", "d", "e", "f", "g", "dp"];
let BAR = ["l0", "l1", "l2", "l3", "l4", "l5", "l6", "l7"];

check("kernel reaches the shell prompt", step_until_uart("$ ", 120000000));
let drv = body_of(cmd("drv"));
check("drv lists the ten extension drivers of the default disk",
      drv.contains("lm75") && drv.contains("pcf8574") && drv.contains("mpu6050") && drv.contains("24c02")
      && drv.contains("hd44780") && drv.contains("ssd1306") && drv.contains("st7789")
      && drv.contains("max7219") && drv.contains("hc595") && drv.contains("seg7"));

// ===== i2c: lm75, pcf8574, mpu6050 =========================================
no_err("lm75", cmd("dev add temp lm75 i2c0 48"));
out_is("lm75 reads 25.0 C in tenths", cmd("io temp rd"), "250");
device_event(1, "temp_c", -5.5);
out_is("a negative temperature is signed", cmd("io temp rd"), "-55");
no_err("pcf8574", cmd("dev add out pcf8574 i2c0 20"));
out_is("write the port", cmd("io out wr 0x5A"), "");
same("the expander's port holds the byte", device_value(2, "port"), 0x5A);
out_is("read it back", cmd("io out rd"), "90");
device_event(1, "temp_c", 30.5);
out_is("sensor to expander in a script", cmd("set t io temp rd"), "");
out_is("", cmd("if $t gt 300 io out wr 1"), "");
same("the automation drove the expander", device_value(2, "port"), 1);
out_is("free two slots", cmd("dev rm temp"), "");
out_is("", cmd("dev rm out"), "");

no_err("mpu6050 (init wakes it)", cmd("dev add imu mpu6050 i2c0 68"));
out_is("acceleration X at rest", cmd("io imu rd 0"), "0");
out_is("acceleration Z is 1 g", cmd("io imu rd 2"), "16384");
out_is("raw temperature", cmd("io imu rd 3"), "5264");
out_is("gyro Z", cmd("io imu rd 6"), "0");
out_is("a reading the chip does not have", cmd("io imu rd 7"), "!15");
out_is("", cmd("dev rm imu"), "");

// ===== i2c: hd44780 behind a PCF8574 backpack ==============================
no_err("hd44780", cmd("dev add lcd hd44780 i2c0 27"));
same("init clears the screen", device_value(4, "screen"), "                \n                ");
out_is("print through a redirect", cmd("say Hello >@lcd"), "");
same("the text and the newline", device_value(4, "screen"), "Hello           \n                ");
out_is("cursor to row 2", cmd("io lcd ctl 1 64"), "");
out_is("", cmd("io lcd wr 65"), "");
same("a character on row 2", device_value(4, "screen"), "Hello           \nA               ");
out_is("clear", cmd("io lcd ctl 0"), "");
same("the screen is blank", device_value(4, "screen"), "                \n                ");
out_is("an unknown ctl", cmd("io lcd ctl 2"), "!15");
out_is("", cmd("dev rm lcd"), "");

// ===== i2c: ssd1306 ========================================================
no_err("ssd1306", cmd("dev add oled ssd1306 i2c0 3C"));
same("init clears the panel", device_px(5, 10, 16), 0);
out_is("column 10, page 2", cmd("io oled ctl 10 2"), "");
out_is("eight lit pixels", cmd("io oled wr 0xFF"), "");
out_is("a pattern in the next column", cmd("io oled wr 0x81"), "");
check("column 10 rows 16..23 are lit", device_px(5, 10, 16) != 0 && device_px(5, 10, 23) != 0);
check("the page below is dark", device_px(5, 10, 24) == 0);
check("column 11 shows bits 0 and 7 only",
      device_px(5, 11, 16) != 0 && device_px(5, 11, 17) == 0 && device_px(5, 11, 23) != 0);
out_is("a column past the panel", cmd("io oled ctl 128 0"), "!15");
out_is("a page past the panel", cmd("io oled ctl 0 8"), "!15");
out_is("", cmd("dev rm oled"), "");

// ===== spi: max7219, 74hc595, st7789, echo =================================
no_err("max7219 on LOAD PB2", cmd("dev add mx max7219 spi0 10"));
check("init leaves the matrix blank", device_px(6, 0, 0) == 0 && device_px(6, 7, 7) == 0);
out_is("row 0 = 0x81", cmd("io mx ctl 0 0x81"), "");
check("row 0 columns 0 and 7 are lit", device_px(6, 0, 0) != 0 && device_px(6, 7, 0) != 0);
check("column 1 is dark", device_px(6, 1, 0) == 0);
out_is("a row the matrix does not have", cmd("io mx ctl 8 1"), "!15");
out_is("every row", cmd("io mx wr 0x18"), "");
check("row 5 shows 0x18", device_px(6, 3, 5) != 0 && device_px(6, 4, 5) != 0 && device_px(6, 0, 5) == 0);
check("and row 0 was replaced", device_px(6, 0, 0) == 0);
no_err("74hc595 on latch PB0", cmd("dev add sr hc595 spi0 8"));
same("init clears the outputs", device_value(7, "q"), 0);
out_is("write 0xA5", cmd("io sr wr 0xA5"), "");
same("the latch copied it to Q", device_value(7, "q"), 0xA5);
out_is("rd returns the last value", cmd("io sr rd"), "165");
check("the 595's traffic did not latch into the max7219", device_px(6, 3, 5) != 0 && device_px(6, 0, 0) == 0);
out_is("", cmd("dev rm mx"), "");
out_is("", cmd("dev rm sr"), "");

no_err("st7789 on DC PB1, CS PB3", cmd("dev add tft st7789 spi0 9 11"));
out_is("cell (2, 3)", cmd("io tft ctl 2 3"), "");
out_is("red", cmd("io tft wr 0xF800"), "");
same("the cell is red", device_px(8, 16, 24), 0xFF0000);
same("its far corner too", device_px(8, 23, 31), 0xFF0000);
same("the next cell is untouched", device_px(8, 24, 24), 0);
out_is("cell (0, 0) blue", cmd("io tft ctl 0 0"), "");
out_is("", cmd("io tft wr 0x001F"), "");
same("blue", device_px(8, 0, 0), 0x0000FF);
out_is("a cell off the screen", cmd("io tft ctl 30 0"), "!15");
out_is("", cmd("io tft ctl 0 30"), "!15");
out_is("", cmd("dev rm tft"), "");
out_is("spi echo answers byte + 1", cmd("io spi0 rd 0x41"), "66");

// ===== gpio: 7-segment, led bar, led =======================================
no_err("seg7 on PA0..PA7", cmd("dev add d7 seg7 0"));
same("init blanks the digit", bits(10, SEG), 0);
out_is("digit 2", cmd("io d7 wr 2"), "");
same("a b d e g", bits(10, SEG), 0x5B);
out_is("digit F", cmd("io d7 wr 15"), "");
same("a e f g", bits(10, SEG), 0x71);
out_is("raw segments with the point", cmd("io d7 ctl 0 0x80"), "");
same("only dp", bits(10, SEG), 0x80);
out_is("not a hex digit", cmd("io d7 wr 16"), "!15");
out_is("an unknown ctl", cmd("io d7 ctl 1 0"), "!15");
same("the led bar on the same pins sees it", bits(11, BAR), 0x80);
out_is("its pins are held", cmd("io gpio wr 3 1"), "!16");
out_is("a second digit on PA4..PB3 overlaps it: its init faults", cmd("dev add d8 seg7 4"), "E6 6");
no_err("the pins it took before the fault are given back", cmd("io gpio wr 8 0"));
out_is("", cmd("dev rm d7"), "");
no_err("then free for gpio", cmd("io gpio wr 3 1"));
no_err("", cmd("io gpio wr 7 0"));
same("led bar: l3", bits(11, BAR), 0x08);
for p in 0..8 { no_err("bar pin " + p.to_string(), cmd("io gpio wr " + p.to_string() + " 1")); }
same("all eight lit", bits(11, BAR), 0xFF);
no_err("led on PD6", cmd("io gpio wr 30 1"));
same("lit", device_pin(12, "anode"), 1);
out_is("an output pin reads back its level", cmd("io gpio rd 30"), "1");
no_err("toggle it", cmd("io gpio ctl 3 30"));
same("off", device_pin(12, "anode"), 0);
out_is("and after the toggle", cmd("io gpio rd 30"), "0");

// ===== pwm: rgb led ========================================================
no_err("red on OC1A (PD5)", cmd("dev add red pwm 0"));
no_err("green on OC1B (PD4)", cmd("dev add grn pwm 1"));
out_is("red full", cmd("io red wr 255"), "");
out_is("green off", cmd("io grn wr 0"), "");
wait(40000);
same("r high", device_pin(13, "r"), 1);
same("g low", device_pin(13, "g"), 0);
out_is("swap", cmd("io red wr 0"), "");
out_is("", cmd("io grn wr 255"), "");
wait(40000);
same("r low", device_pin(13, "r"), 0);
same("g high", device_pin(13, "g"), 1);
out_is("", cmd("dev rm red"), "");
out_is("", cmd("dev rm grn"), "");
no_err("blue on OC2 (PD7)", cmd("dev add blu pwm 2"));
out_is("", cmd("io blu wr 255"), "");
wait(40000);
same("b high", device_pin(13, "b"), 1);
out_is("", cmd("dev rm blu"), "");

// ===== xint: push button ===================================================
no_err("INT0 counting falling edges", cmd("dev add btn xint 0 2"));
out_is("no presses yet", cmd("io btn rd"), "0");
for k in 0..3 {
    device_drive(14, "pin", 0);
    wait(2000);
    device_drive(14, "pin", 1);
    wait(2000);
}
out_is("three presses", cmd("io btn ctl 0"), "3");
out_is("cleared", cmd("io btn rd"), "0");
out_is("", cmd("dev rm btn"), "");

// ===== adc: potentiometer ==================================================
device_event(15, "wiper", 700);
out_is("the wiper on ADC1", cmd("io adc0 rd 1"), "700");
device_event(15, "wiper", 0);
out_is("turned down", cmd("io adc0 rd 1"), "0");
device_event(15, "wiper", 1023);
out_is("turned up", cmd("io adc0 rd 1"), "1023");

// ===== gpio inputs: joystick ===============================================
for p in 18..24 { no_err("pull-up on pin " + p.to_string(), cmd("io gpio ctl 1 " + p.to_string())); }
out_is("released reads high", cmd("io gpio rd 18"), "1");
device_drive(16, "u", 0);
out_is("up pressed", cmd("io gpio rd 18"), "0");
out_is("down still released", cmd("io gpio rd 19"), "1");
device_drive(16, "u", 1);
device_drive(16, "set", 0);
out_is("set pressed", cmd("io gpio rd 22"), "0");
out_is("up released", cmd("io gpio rd 18"), "1");
device_drive(16, "set", 1);

// ===== part 2: 24C02 at 0x50, booted from 0x56 =============================
eeprom_write(0x3F1, 0x56);
unload_devices();
load_device("tests/devices/disk_devices.rhai");   // 0
load_device("i2c_eeprom");                        // 1
reset();
check("boots from the disk at 0x56", step_until_uart("$ ", 120000000));
check("the 24C02 is declared", body_of(cmd("dev")).contains("rom 24c02 blk"));
out_is("an erased cell", cmd("io rom rd 0"), "255");
out_is("write a cell", cmd("io rom wr 0 0x42"), "");
out_is("the next write waits out the write cycle", cmd("io rom wr 1 7"), "");
out_is("read back", cmd("io rom rd 0"), "66");
out_is("", cmd("io rom rd 1"), "7");
out_is("past the end", cmd("io rom rd 256"), "!15");
out_is("a value from a variable", cmd("set i 18"), "");
out_is("", cmd("io rom wr $i $i * 2"), "");
out_is("back to back writes", cmd("io rom wr 19 38"), "");
out_is("", cmd("io rom rd 18"), "36");
out_is("", cmd("io rom rd 19"), "38");

// ===== part 2: UART loopback ===============================================
// The console is on the same USART, so the loopback is wired only while the
// script `lb` holds the UART: it flushes the receiver, sends 'U' (85), reads
// the echo into $a, checks that nothing else is waiting ($b), sends 'V' as a
// marker for the test, then flushes and unlocks once the loopback is gone.
uart_clear();
uart_send("run lb");
uart_byte(13);
check("the command line is taken", step_until_uart("\n", 20000000));
load_device("uart_loopback");                     // 2
check("the script sends its marker", step_until_uart("V", 80000000));
check("it sent the test byte before it", uart_text().contains("UV"));
unload_devices();
load_device("tests/devices/disk_devices.rhai");
check("the script ends", step_until_uart("$ ", 80000000));
out_is("the byte came back, and only once", cmd("cat r"), "85 0\n");
out_is("the console works again", cmd("say ok"), "ok");
