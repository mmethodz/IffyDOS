use serde_json::{Value, json};
use std::{
    fs,
    io::{self, BufRead, Write},
    path::Path,
    sync::Arc,
};
use x64u_board::{
    Board, Client, Output, ResetMode, Roms, Settings,
    machine::{drive::Unit, sid},
};

fn region<'a>(q: &Value, bytes: &'a [u8], default_length: usize) -> Result<&'a [u8], &'static str> {
    let address = q["address"].as_u64().unwrap_or(0) as usize;
    let length = q["length"].as_u64().map_or(default_length, |n| n as usize);
    bytes
        .get(address..address.saturating_add(length))
        .ok_or("Read outside RAM")
}

// An output adapter enables the core's packed palette capture. Keeping it
// inactive leaves audio and network presentation disabled during stepped tests.
struct Capture;
impl Output for Capture {
    fn active(&self) -> bool {
        false
    }
    fn heard_here(&self) -> bool {
        false
    }
    fn frame(&self, _: &[u8], _: &[sid::Frame], _: bool) {}
}

fn screen(b: &Board) -> String {
    let ram = &b.sys.computer().memory.ram;
    (0..25)
        .map(|row| {
            ram[0x400 + row * 40..0x400 + (row + 1) * 40]
                .iter()
                .map(|n| {
                    let n = n & 127;
                    char::from(if n < 32 { n + 64 } else { n })
                })
                .collect::<String>()
                .trim_end()
                .to_owned()
        })
        .collect::<Vec<_>>()
        .join("\n")
        .trim()
        .to_owned()
}
fn step(b: &mut Board, n: u64) {
    for _ in 0..n {
        b.step_picture();
    }
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().collect();
    let mut settings = Settings::initial(&json!({}))?;
    settings.stock = args.iter().any(|a| a == "--c64");
    settings.ntsc = args.iter().any(|a| a == "--ntsc");
    settings.mode = 0;
    settings.index = 0;
    let client = Client::start(
        Roms::load(Path::new(args.get(1).ok_or("Pass ROM directory")?))?,
        settings,
        Some(Arc::new(Capture)),
    )?;
    {
        let mut b = client.lock();
        if let Some(disk) = args.get(2).filter(|a| !a.starts_with("--")) {
            b.mount(Unit::Eight, Some(&fs::read(disk)?))?;
        }
        b.reset(ResetMode::PowerCycle);
        b.paused = true;
        b.warp = true;
    }
    println!("{}", json!({"started":true,"core":"X64U native board"}));
    io::stdout().flush()?;
    for line in io::stdin().lock().lines() {
        let q: Value = serde_json::from_str(&line?)?;
        if q["op"] == "quit" {
            break;
        }
        let result = (|| -> Result<Value, Box<dyn std::error::Error>> {
            let mut b = client.lock();
            match q["op"].as_str().unwrap_or("") {
                "step" => step(&mut b, q["frames"].as_u64().unwrap_or(1)),
                "type" => b.type_text(q["text"].as_str().unwrap_or("")),
                "key" => b.key(&q),
                "tap" => {
                    let code = q["code"].as_str().unwrap_or("");
                    b.key(&json!({"code":code,"pressed":true}));
                    step(&mut b, 3);
                    b.key(&json!({"code":code,"pressed":false}));
                    step(&mut b, 3);
                }
                "reset" => b.reset(if q["power"].as_bool().unwrap_or(false) {
                    ResetMode::PowerCycle
                } else {
                    ResetMode::Cpu
                }),
                "ram" => {
                    let bytes = region(&q, &b.sys.computer().memory.ram[..], 1)?;
                    return Ok(json!({"bytes":bytes}));
                }
                "drive" => {
                    let state = b.sys.checkpoint();
                    let drive = state
                        .computer
                        .devices()
                        .drive(Unit::Eight)
                        .ok_or("Drive 8 absent")?;
                    let r = drive.cpu.registers();
                    let bytes = region(&q, &drive.ram()[..], 2048)?;
                    let serial: Vec<_> = (0..16).map(|reg| drive.via(false, reg)).collect();
                    let controller: Vec<_> = (0..16).map(|reg| drive.via(true, reg)).collect();
                    return Ok(json!({"bytes":bytes,"pc":r.pc,"a":r.a,"x":r.x,"y":r.y,
                        "s":r.s,"p":r.p,"cycles":drive.cycles,"halfTrack":drive.half_track(),
                        "motor":drive.motor(),"serial":serial,"controller":controller}));
                }
                "capture" => {
                    step(&mut b, 1);
                    let dots = &b.dots;
                    if dots.is_empty() || dots.len() % 192 != 0 {
                        return Err(
                            "The native core did not produce a complete palette frame".into()
                        );
                    }
                    fs::write(q["path"].as_str().ok_or("Pass raw palette path")?, dots)?;
                    return Ok(
                        json!({"width":384,"height":dots.len()/192,"format":"palette-indices-packed-u4-low-first",
                        "palette":b.io.colours()}),
                    );
                }
                "screen" => {}
                _ => return Err("Unknown op".into()),
            }
            Ok(
                json!({"screen":screen(&b),"clock":b.clock(),"frames":b.pictures(),"pc":b.sys.computer().cpu.registers().pc,
                "boardReady":b.ready(),"cursorRow":b.sys.computer().memory.ram[0xd6]}),
            )
        })();
        println!(
            "{}",
            result.unwrap_or_else(|e| json!({"error":e.to_string()}))
        );
        io::stdout().flush()?;
    }
    Ok(())
}
