// ikOS stack safety.
//
// Process stacks are fixed (kernel/memory.ik). ls, rm and pwd walk the tree
// iteratively, so their stack use does not grow with depth; script nesting is
// refused when the calling process lacks stack; and a corrupted stack canary
// is caught by the scheduler, which restarts the shell.

fn cmd(line) {
    uart_clear();
    uart_send(line);
    uart_byte(13);
    step_until_uart("$ ", 300000000);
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

// Free stack bytes `ps` reports for pid 0.
fn shell_free() {
    let b = body_of(cmd("ps"));
    let f = b.split(" ");
    if f.len() < 3 { return -1; }
    parse_int(f[2])
}

build("boot.ik");
load_device("tests/devices/disk_basic.rhai");   // boot disk: /etc/boot + root volume
check("kernel reaches the shell prompt", step_until_uart("$ ", 40000000));

let ps = body_of(cmd("ps"));
check("ps shows pid, state and free stack bytes", ps.starts_with("0 X ") && ps.split(" ").len() == 3);

// ===== deep trees in constant stack =========================================
out_is("top directory", cmd("mkd ext"), "");
let p = "ext";
for i in 0..14 { p += "/d"; cmd("mkd " + p); }
out_is("a file at the bottom", cmd("say deep > " + p + "/f"), "");
let before = shell_free();
let tree = body_of(cmd("ls ext"));
check("ls draws 13 levels", tree.contains("                                                `-- d/ ..."));
check("ls elides the levels beyond 13", tree.contains("d/ ..."));
out_is("cd to the bottom", cmd("cd " + p), "");
out_is("pwd prints the whole path", cmd("pwd"), "/" + p);
out_is("the file is there", cmd("cat f"), "deep\n");
out_is("back to the root", cmd("cd /"), "");
let after = shell_free();
check("ls/cd/pwd on a 15-level tree left the shell stack headroom > 64 B", after > 64);
log("shell stack headroom: " + before + " B before, " + after + " B after");
out_is("rm removes the 15-level tree", cmd("rm ext/d"), "");
out_is("nothing left under the top directory", cmd("ls ext"), "ext/");

// ===== script nesting ======================================================
out_is("script a runs b", cmd("say run b > a"), "");
out_is("script b runs a", cmd("say run a > b"), "");
check("mutual recursion stops with an error", body_of(cmd("run a")).ends_with("?"));
out_is("the shell is intact", cmd("say alive"), "alive");

// ===== stack canary =========================================================
// Clobber the lowest byte of the shell stack (STK0_BOT = 0x06A0). The scheduler
// checks it when the shell yields while waiting for input.
uart_clear();
uart_send("poke 06A0 00");
uart_byte(13);
check("the scheduler reports the overrun and restarts the shell (init, prompt)",
      step_until_uart("!stk 0\n\n/$ ", 20000000));
out_is("the restarted shell works", cmd("say alive"), "alive");
check("the canary is intact again", shell_free() > 0);
