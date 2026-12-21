//! Smart Insole PC — нативная часть.
//! Подключение стелек: USB / последовательный порт (основной способ, без задержек Bluetooth)
//! и Bluetooth LE (запасной). Оба источника шлют в интерфейс одинаковые события `insole://frames`.

mod ble;
mod serial;

use serde::Serialize;
use std::time::{SystemTime, UNIX_EPOCH};
use tauri::{AppHandle, Emitter};

/// Пачка кадров от одной стельки. Кадр = [t_us, c1, c2, …].
#[derive(Clone, Serialize)]
pub struct FramesEvent {
    pub side: String,
    pub source: String,
    /// Время приёма пачки на компьютере, мс от эпохи (для оценки задержки).
    pub host_ms: f64,
    pub frames: Vec<Vec<f64>>,
}

/// Состояние подключения и текстовые сообщения стельки.
#[derive(Clone, Serialize)]
pub struct StatusEvent {
    pub side: String,
    pub source: String,
    pub connected: bool,
    pub message: String,
}

pub fn now_ms() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs_f64() * 1000.0).unwrap_or(0.0)
}

pub fn emit_frames(app: &AppHandle, side: &str, source: &str, frames: Vec<Vec<f64>>) {
    if frames.is_empty() {
        return;
    }
    let _ = app.emit(
        "insole://frames",
        FramesEvent { side: side.into(), source: source.into(), host_ms: now_ms(), frames },
    );
}

pub fn emit_status(app: &AppHandle, side: &str, source: &str, connected: bool, message: impl Into<String>) {
    let _ = app.emit(
        "insole://status",
        StatusEvent { side: side.into(), source: source.into(), connected, message: message.into() },
    );
}

/// Сохранить текстовый файл (экспорт CSV). Путь выбирает пользователь в системном окне.
#[tauri::command]
fn save_text(path: String, content: String) -> Result<(), String> {
    std::fs::write(&path, content).map_err(|e| format!("Не удалось сохранить {path}: {e}"))
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .manage(serial::SerialState::default())
        .manage(ble::BleState::default())
        .invoke_handler(tauri::generate_handler![
            save_text,
            serial::serial_ports,
            serial::serial_open,
            serial::serial_close,
            serial::serial_write,
            ble::ble_scan,
            ble::ble_connect,
            ble::ble_disconnect,
        ])
        .run(tauri::generate_context!())
        .expect("ошибка запуска Smart Insole PC");
}
