//! The command socket: JSON lines on 127.0.0.1 (protocol 1, spec R5). One
//! reader thread and one writer thread per connection; replies and event
//! lines share the writer, so a line is never interleaved with another.

use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread;

use crossbeam_channel::unbounded;
use serde_json::{json, Value};

use crate::commands::{self, Reply};
use crate::{events, log, PROTOCOL, VERSION};

pub const DEFAULT_PORT: u16 = 7878;

static NEXT_CONN: AtomicU64 = AtomicU64::new(1);

pub fn port() -> u16 {
    std::env::var("MCSM_HARNESS_PORT")
        .ok()
        .and_then(|p| p.parse().ok())
        .unwrap_or(DEFAULT_PORT)
}

pub fn start() {
    let port = port();
    let r = thread::Builder::new()
        .name("harness-server".into())
        .spawn(move || {
            let listener = match TcpListener::bind(("127.0.0.1", port)) {
                Ok(l) => l,
                Err(e) => {
                    log::line(&format!("listen 127.0.0.1:{port} failed: {e}"));
                    return;
                }
            };
            log::line(&format!("listening on 127.0.0.1:{port}"));
            for s in listener.incoming().flatten() {
                let _ = thread::Builder::new()
                    .name("harness-conn".into())
                    .spawn(move || serve(s));
            }
        });
    if let Err(e) = r {
        log::line(&format!("server thread failed: {e}"));
    }
}

fn serve(stream: TcpStream) {
    let conn = NEXT_CONN.fetch_add(1, Ordering::Relaxed);
    let _ = stream.set_nodelay(true);
    let (tx, rx) = unbounded::<String>();
    let Ok(mut w) = stream.try_clone() else {
        return;
    };
    let writer = thread::spawn(move || {
        for line in rx {
            if w.write_all(line.as_bytes())
                .and_then(|_| w.write_all(b"\n"))
                .is_err()
            {
                break;
            }
        }
    });
    let hello = json!({
        "harness": "mcsm",
        "protocol": PROTOCOL,
        "build": VERSION,
        "pid": std::process::id(),
        "conn": conn,
        "commands": commands::names(),
    });
    let _ = tx.send(hello.to_string());
    for line in BufReader::new(stream).lines() {
        let Ok(line) = line else { break };
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        let req: Value = match serde_json::from_str(line) {
            Ok(v) => v,
            Err(e) => {
                let _ = tx.send(
                    json!({"id": null, "ok": false, "error": format!("bad json: {e}")}).to_string(),
                );
                continue;
            }
        };
        let id = req.get("id").cloned().unwrap_or(Value::Null);
        commands::dispatch(req, Reply::new(id, conn, tx.clone()));
    }
    events::unsubscribe(conn);
    drop(tx);
    let _ = writer.join();
}
