//! S06 harness: runs one synthetic scenario against the port's real
//! save-read modules and writes the probe's records.
//!
//! usage: lfc-s06-harness SCENARIO RECORDS.jsonl   (facts on stdout)
//!        lfc-s06-harness --list
//! Environment: LFC_S06_SAVES (disposable save root, required),
//! LFC_S06_DELIVERY=1 (enables the probe; off by default),
//! LFC_S06_CLOCK_BASE (host clock carried across a restart).
#![allow(unused, dead_code, non_snake_case, clippy::all)]

mod modules;
mod probe;
mod runtime;
mod scenarios;
mod sha256;
mod weather;

use probe::{Port, V};

fn json(facts: &[(String, V)]) -> String {
    let body: Vec<String> = facts
        .iter()
        .map(|(k, v)| match v {
            V::I(i) => format!("\"{k}\":{i}"),
            V::B(b) => format!("\"{k}\":{b}"),
            V::S(s) => format!("\"{k}\":\"{s}\""),
        })
        .collect();
    format!("{{{}}}", body.join(","))
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.get(1).map(String::as_str) == Some("--list") {
        println!("{}", scenarios::NAMES.join("\n"));
        return;
    }
    if args.get(1).map(String::as_str) == Some("--sha256") {
        println!("{}", sha256::hex(args.get(2).map_or(&[][..], |s| s.as_bytes())));
        return;
    }
    let (Some(name), Some(out)) = (args.get(1), args.get(2)) else {
        eprintln!("usage: lfc-s06-harness SCENARIO RECORDS.jsonl");
        std::process::exit(2);
    };
    let port = if name == "probe_disabled" { Port::new(false) } else { Port::from_env() };
    let env = scenarios::Env::new(port);
    let facts = scenarios::run(name, &env);
    let lines = env.port.finish();
    let text: String = lines.iter().map(|l| format!("{l}\n")).collect();
    std::fs::write(out, text).expect("records");
    println!("{}", json(&facts));
}
