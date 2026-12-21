//! Проводное подключение стельки через USB (виртуальный COM-порт ESP32-C6 «USB JTAG/serial debug unit»).
//!
//! Стелька шлёт текстовые строки, по одной на кадр:
//!   `D;<t_us>;<c1>;…;<c8>`   (рекомендуемый формат, см. firmware-usb/README.md)
//!   `<t_us>;<c1>;…;<c8>;`     (как в CSV-записях — тоже принимается)
//! Любые другие строки (например `step +4 total=4 …` или приветствие прошивки) уходят в журнал.

use crate::{emit_frames, emit_status};
use serde::Serialize;
use std::collections::HashMap;
use std::io::{ErrorKind, Read, Write};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};
use tauri::{AppHandle, State};

struct Conn {
    stop: Arc<AtomicBool>,
    thread: Option<JoinHandle<()>>,
    writer: Arc<Mutex<Option<Box<dyn serialport::SerialPort>>>>,
}

#[derive(Default)]
pub struct SerialState {
    conns: Mutex<HashMap<String, Conn>>,
}

#[derive(Serialize)]
pub struct PortInfo {
    pub name: String,
    pub description: String,
    /// Похоже на стельку (ESP32: VID 303A, или мосты CH340/CP210x).
    pub likely_insole: bool,
}

#[tauri::command]
pub fn serial_ports() -> Result<Vec<PortInfo>, String> {
    let ports = serialport::available_ports().map_err(|e| format!("Не удалось получить список портов: {e}"))?;
    let mut out: Vec<PortInfo> = ports
        .into_iter()
        .map(|p| {
            let (description, likely) = match &p.port_type {
                serialport::SerialPortType::UsbPort(u) => {
                    let prod = u.product.clone().unwrap_or_default();
                    let manu = u.manufacturer.clone().unwrap_or_default();
                    let likely = u.vid == 0x303A || u.vid == 0x1A86 || u.vid == 0x10C4;
                    let text = if prod.is_empty() && manu.is_empty() {
                        format!("USB {:04X}:{:04X}", u.vid, u.pid)
                    } else {
                        format!("{} {}", manu, prod).trim().to_string()
                    };
                    (text, likely)
                }
                serialport::SerialPortType::BluetoothPort => ("Bluetooth COM".into(), false),
                serialport::SerialPortType::PciPort => ("PCI".into(), false),
                serialport::SerialPortType::Unknown => ("".into(), false),
            };
            PortInfo { name: p.port_name, description, likely_insole: likely }
        })
        .collect();
    out.sort_by(|a, b| b.likely_insole.cmp(&a.likely_insole).then(a.name.cmp(&b.name)));
    Ok(out)
}

fn parse_frame(line: &str) -> Option<Vec<f64>> {
    let body = line.strip_prefix("D;").or_else(|| line.strip_prefix("D,")).unwrap_or(line);
    let first = body.chars().next()?;
    if !(first.is_ascii_digit() || first == '-') {
        return None;
    }
    let mut out = Vec::with_capacity(17);
    for part in body.split(|c| c == ';' || c == ',' || c == '\t' || c == ' ') {
        let p = part.trim();
        if p.is_empty() {
            continue;
        }
        out.push(p.parse::<f64>().ok()?);
    }
    if out.len() >= 3 {
        Some(out)
    } else {
        None
    }
}

fn close_conn(state: &SerialState, side: &str) {
    let conn = state.conns.lock().unwrap().remove(side);
    if let Some(mut c) = conn {
        c.stop.store(true, Ordering::SeqCst);
        if let Some(t) = c.thread.take() {
            let _ = t.join();
        }
    }
}

#[tauri::command]
pub fn serial_open(app: AppHandle, state: State<'_, SerialState>, port: String, baud: u32, side: String) -> Result<(), String> {
    close_conn(&state, &side);
    let mut sp = serialport::new(&port, baud)
        .timeout(Duration::from_millis(20))
        .open()
        .map_err(|e| format!("Порт {port} не открылся: {e}. Закройте другие программы, которые его используют (Arduino, esptool, браузер)."))?;
    // DTR=1, RTS=0: так ESP32 не уходит в сброс/загрузчик при открытии порта.
    let _ = sp.write_data_terminal_ready(true);
    let _ = sp.write_request_to_send(false);
    let writer = Arc::new(Mutex::new(sp.try_clone().ok()));

    let stop = Arc::new(AtomicBool::new(false));
    let stop2 = stop.clone();
    let side2 = side.clone();
    let app2 = app.clone();
    let port2 = port.clone();
    let thread = std::thread::spawn(move || {
        emit_status(&app2, &side2, "usb", true, format!("Открыт {port2}, жду данные…"));
        let mut buf = [0u8; 4096];
        let mut line: Vec<u8> = Vec::with_capacity(256);
        let mut batch: Vec<Vec<f64>> = Vec::new();
        let mut last_emit = Instant::now();
        let mut got_frames = false;
        let mut last_data = Instant::now();
        let mut warned = false;
        while !stop2.load(Ordering::SeqCst) {
            match sp.read(&mut buf) {
                Ok(0) => {}
                Ok(n) => {
                    for &b in &buf[..n] {
                        if b == b'\n' || b == b'\r' {
                            if !line.is_empty() {
                                let text = String::from_utf8_lossy(&line).trim().to_string();
                                line.clear();
                                if let Some(f) = parse_frame(&text) {
                                    if !got_frames {
                                        got_frames = true;
                                        emit_status(&app2, &side2, "usb", true, "Данные идут");
                                    }
                                    last_data = Instant::now();
                                    warned = false;
                                    batch.push(f);
                                } else if !text.is_empty() {
                                    emit_status(&app2, &side2, "usb", true, text);
                                }
                            }
                        } else if line.len() < 1024 {
                            line.push(b);
                        }
                    }
                }
                Err(e) if e.kind() == ErrorKind::TimedOut => {}
                Err(e) => {
                    emit_status(&app2, &side2, "usb", false, format!("Порт закрыт: {e}"));
                    return;
                }
            }
            // Отдаём кадры в интерфейс пачками раз в ~16 мс (60 раз в секунду).
            if !batch.is_empty() && last_emit.elapsed() >= Duration::from_millis(16) {
                emit_frames(&app2, &side2, "usb", std::mem::take(&mut batch));
                last_emit = Instant::now();
            }
            if !warned && last_data.elapsed() > Duration::from_secs(3) {
                warned = true;
                let msg = if got_frames {
                    "Данные перестали приходить"
                } else {
                    "Порт открыт, но кадров нет. Нужна прошивка с потоком по USB (см. firmware-usb/README.md)"
                };
                emit_status(&app2, &side2, "usb", true, msg);
            }
        }
        emit_status(&app2, &side2, "usb", false, "Отключено");
    });
    state.conns.lock().unwrap().insert(side, Conn { stop, thread: Some(thread), writer });
    Ok(())
}

#[tauri::command]
pub fn serial_close(state: State<'_, SerialState>, side: String) -> Result<(), String> {
    close_conn(&state, &side);
    Ok(())
}

/// Отправить строку в стельку (например, команду прошивке).
#[tauri::command]
pub fn serial_write(state: State<'_, SerialState>, side: String, text: String) -> Result<(), String> {
    let conns = state.conns.lock().unwrap();
    let c = conns.get(&side).ok_or("Стелька не подключена по USB")?;
    let mut w = c.writer.lock().unwrap();
    let port = w.as_mut().ok_or("Порт недоступен для записи")?;
    port.write_all(text.as_bytes()).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::parse_frame;
    #[test]
    fn frames() {
        assert_eq!(parse_frame("D;100;1;-2;3").unwrap(), vec![100.0, 1.0, -2.0, 3.0]);
        assert_eq!(parse_frame("135645717;-2;-9;12;21;6;14;-22;-3;").unwrap().len(), 9);
        assert!(parse_frame("step +4 total=4 stride=1.10s").is_none());
        assert!(parse_frame("Smart insole firmware 2.0.0").is_none());
    }
}
