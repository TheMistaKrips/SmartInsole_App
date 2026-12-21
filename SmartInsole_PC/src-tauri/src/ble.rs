//! Запасное подключение по Bluetooth LE (как в мобильном приложении).
//! Сервис и характеристики — из прошивки (docs/PROTOCOL.md).

use crate::{emit_frames, emit_status};
use btleplug::api::{Central, Manager as _, Peripheral as _, ScanFilter};
use btleplug::platform::{Adapter, Manager, Peripheral};
use futures::StreamExt;
use serde::Serialize;
use std::collections::HashMap;
use std::time::Duration;
use tauri::async_runtime::JoinHandle;
use tauri::{AppHandle, State};
use tokio::sync::Mutex;
use uuid::Uuid;

const SERVICE: Uuid = Uuid::from_u128(0x12345678_aaaa_aaaa_aaaa_1234567890ab);
const DATA: Uuid = Uuid::from_u128(0x87654321_aaaa_aaaa_aaaa_abcdefabcdef);
const TYPE: Uuid = Uuid::from_u128(0xabcdefab_1234_5678_90ab_abcdefabcdef);

struct Conn {
    peripheral: Peripheral,
    task: JoinHandle<()>,
}

#[derive(Default)]
pub struct BleState {
    adapter: Mutex<Option<Adapter>>,
    found: Mutex<HashMap<String, Peripheral>>,
    conns: Mutex<HashMap<String, Conn>>,
}

#[derive(Serialize)]
pub struct BleDevice {
    pub id: String,
    pub name: String,
    pub rssi: i16,
    pub likely_insole: bool,
}

async fn adapter(state: &BleState) -> Result<Adapter, String> {
    let mut a = state.adapter.lock().await;
    if a.is_none() {
        let manager = Manager::new().await.map_err(|e| format!("Bluetooth недоступен: {e}"))?;
        let list = manager.adapters().await.map_err(|e| e.to_string())?;
        *a = Some(list.into_iter().next().ok_or("Bluetooth-адаптер не найден")?);
    }
    Ok(a.clone().unwrap())
}

#[tauri::command]
pub async fn ble_scan(state: State<'_, BleState>, seconds: Option<u64>) -> Result<Vec<BleDevice>, String> {
    let ad = adapter(&state).await?;
    ad.start_scan(ScanFilter::default()).await.map_err(|e| format!("Поиск не запустился: {e}"))?;
    tokio::time::sleep(Duration::from_secs(seconds.unwrap_or(4))).await;
    let _ = ad.stop_scan().await;
    let mut out = Vec::new();
    let mut found = state.found.lock().await;
    for p in ad.peripherals().await.map_err(|e| e.to_string())? {
        let Ok(Some(props)) = p.properties().await else { continue };
        let name = props.local_name.clone().unwrap_or_default();
        let likely = name.to_lowercase().contains("insole") || props.services.contains(&SERVICE);
        if name.is_empty() && !likely {
            continue;
        }
        let id = p.id().to_string();
        out.push(BleDevice { id: id.clone(), name: if name.is_empty() { "Без имени".into() } else { name }, rssi: props.rssi.unwrap_or(-100), likely_insole: likely });
        found.insert(id, p);
    }
    out.sort_by(|a, b| b.likely_insole.cmp(&a.likely_insole).then(b.rssi.cmp(&a.rssi)));
    Ok(out)
}

/// Кадр BLE: 5 байт времени (мкс, LE) + каналы по 12 бит младшими битами вперёд, значение = сырое − 2048.
fn decode(bytes: &[u8], ch: usize) -> Vec<Vec<f64>> {
    let fs = 5 + (ch * 12 + 7) / 8;
    let mut out = Vec::new();
    let mut off = 0;
    while off + fs <= bytes.len() {
        let mut ts: u64 = 0;
        for i in (0..5).rev() {
            ts = ts * 256 + bytes[off + i] as u64;
        }
        let mut frame = Vec::with_capacity(ch + 1);
        frame.push(ts as f64);
        let (mut bit_buf, mut bit_count, mut p) = (0u32, 0u32, off + 5);
        for _ in 0..ch {
            while bit_count < 12 {
                bit_buf |= (bytes[p] as u32) << bit_count;
                p += 1;
                bit_count += 8;
            }
            frame.push(((bit_buf & 0x0FFF) as i32 - 2048) as f64);
            bit_buf >>= 12;
            bit_count -= 12;
        }
        out.push(frame);
        off += fs;
    }
    out
}

fn channels_for_len(len: usize) -> usize {
    if len % 29 == 0 && len % 17 != 0 { 16 } else { 8 }
}

/// Подключиться. Возвращает сторону, которую сообщила стелька ("left"/"right"), если удалось прочитать.
#[tauri::command]
pub async fn ble_connect(app: AppHandle, state: State<'_, BleState>, id: String, side: String) -> Result<Option<String>, String> {
    if let Some(c) = state.conns.lock().await.remove(&side) {
        c.task.abort();
        let _ = c.peripheral.disconnect().await;
    }
    let p = state.found.lock().await.get(&id).cloned().ok_or("Устройство не найдено, запустите поиск ещё раз")?;
    emit_status(&app, &side, "ble", false, "Подключаюсь по Bluetooth…");
    p.connect().await.map_err(|e| format!("Не удалось подключиться: {e}"))?;
    p.discover_services().await.map_err(|e| e.to_string())?;
    let chars = p.characteristics();
    let mut reported = None;
    if let Some(t) = chars.iter().find(|c| c.uuid == TYPE) {
        if let Ok(v) = p.read(t).await {
            reported = match v.first() {
                Some(1) => Some("right".to_string()),
                Some(2) => Some("left".to_string()),
                _ => None,
            };
        }
    }
    let data = chars.iter().find(|c| c.uuid == DATA).cloned().ok_or("У устройства нет характеристики данных стельки")?;
    p.subscribe(&data).await.map_err(|e| format!("Подписка на данные не удалась: {e}"))?;
    let mut stream = p.notifications().await.map_err(|e| e.to_string())?;
    let app2 = app.clone();
    let side2 = side.clone();
    let task = tauri::async_runtime::spawn(async move {
        emit_status(&app2, &side2, "ble", true, "Подключено по Bluetooth");
        let mut batch = Vec::new();
        let mut last = std::time::Instant::now();
        while let Some(n) = stream.next().await {
            if n.uuid != DATA {
                continue;
            }
            batch.extend(decode(&n.value, channels_for_len(n.value.len())));
            if last.elapsed() >= Duration::from_millis(16) {
                emit_frames(&app2, &side2, "ble", std::mem::take(&mut batch));
                last = std::time::Instant::now();
            }
        }
        emit_status(&app2, &side2, "ble", false, "Bluetooth: соединение потеряно");
    });
    state.conns.lock().await.insert(side, Conn { peripheral: p, task });
    Ok(reported)
}

#[tauri::command]
pub async fn ble_disconnect(app: AppHandle, state: State<'_, BleState>, side: String) -> Result<(), String> {
    if let Some(c) = state.conns.lock().await.remove(&side) {
        c.task.abort();
        let _ = c.peripheral.disconnect().await;
    }
    emit_status(&app, &side, "ble", false, "Отключено");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::decode;
    #[test]
    fn decode_frame() {
        // t = 1, каналы: 0, 1, -1, 2047, -2048, 5, 6, 7
        let vals: [i32; 8] = [0, 1, -1, 2047, -2048, 5, 6, 7];
        let mut b = vec![1u8, 0, 0, 0, 0];
        let (mut buf, mut cnt) = (0u32, 0u32);
        for v in vals {
            buf |= (((v + 2048) as u32) & 0xFFF) << cnt;
            cnt += 12;
            while cnt >= 8 {
                b.push((buf & 0xFF) as u8);
                buf >>= 8;
                cnt -= 8;
            }
        }
        let f = decode(&b, 8);
        assert_eq!(f.len(), 1);
        assert_eq!(f[0], vec![1.0, 0.0, 1.0, -1.0, 2047.0, -2048.0, 5.0, 6.0, 7.0]);
    }
}
