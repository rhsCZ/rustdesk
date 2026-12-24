// Runs the real rdev grab the way RustDesk's start_grab_loop does: grab thread, main run loop,
// set_is_main_thread(false), key presses swallowed. Commands come on stdin.
use rdev::{Event, EventType};
use std::{io::{BufRead, Write}, sync::atomic::{AtomicU64, Ordering::SeqCst}, time::{Duration, SystemTime}};

#[link(name = "CoreFoundation", kind = "framework")]
extern "C" { fn CFRunLoopRun(); }

static CB_STALL: AtomicU64 = AtomicU64::new(0);
static CB_SLOW: AtomicU64 = AtomicU64::new(0);

fn out(s: &str) {
    let t = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH).unwrap().as_millis();
    let mut o = std::io::stdout().lock();
    let _ = writeln!(o, "{t} {s}");
    let _ = o.flush();
}

struct L;
impl log::Log for L {
    fn enabled(&self, _: &log::Metadata) -> bool { true }
    fn log(&self, r: &log::Record) { out(&format!("LOG {} {}", r.level(), r.args())) }
    fn flush(&self) {}
}

fn spawn_grab() {
    std::thread::spawn(|| {
        rdev::set_is_main_thread(false);
        out("GRAB start");
        let r = rdev::grab(|e: Event| {
            let ms = CB_SLOW.load(SeqCst);
            if ms > 0 { std::thread::sleep(Duration::from_millis(ms)); }
            match e.event_type {
                EventType::KeyPress(k) => {
                    out(&format!("DOWN {} {:?}", e.platform_code, k));
                    let ms = CB_STALL.swap(0, SeqCst);
                    if ms > 0 { std::thread::sleep(Duration::from_millis(ms)); }
                    None
                }
                EventType::KeyRelease(k) => { out(&format!("UP {} {:?}", e.platform_code, k)); Some(e) }
                EventType::MouseMove { .. } => { out("MOVE"); Some(e) }
                _ => Some(e),
            }
        });
        out(&format!("GRAB returned {r:?}"));
    });
}

fn main() {
    log::set_logger(&L).unwrap();
    log::set_max_level(log::LevelFilter::Info);
    spawn_grab();
    std::thread::spawn(|| {
        for l in std::io::stdin().lock().lines() {
            let l = l.unwrap_or_default();
            let mut w = l.split_whitespace();
            let (c, n) = (w.next().unwrap_or(""), w.next().and_then(|v| v.parse::<u64>().ok()).unwrap_or(0));
            match c {
                "stall" => dispatch::Queue::main().exec_async(move || {
                    out(&format!("MAIN stall {n}"));
                    std::thread::sleep(Duration::from_millis(n));
                    out("MAIN resumed");
                }),
                "cbslow" => CB_SLOW.store(n, SeqCst),
                "cbstall" => CB_STALL.store(n, SeqCst),
                "exit" => out(&format!("EXIT {:?} grabbed={}", rdev::exit_grab(), rdev::is_grabbed())),
                "grab" => spawn_grab(),
                _ => {}
            }
        }
        std::process::exit(0);
    });
    unsafe { CFRunLoopRun() };
}
