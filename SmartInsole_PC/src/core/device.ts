// Живое подключение стелек: USB/COM-порт (основной способ), Bluetooth LE (запасной), демо-повтор записи.
import { Pedometer, type Recording } from "./detector";
import { PADS, type Side } from "./layout";
import { store } from "./store";

export const isTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

export async function invoke<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  if (!isTauri) throw new Error("Подключение стелек работает только в приложении (npm run tauri dev), не в браузере.");
  const m = await import("@tauri-apps/api/core");
  return m.invoke<T>(cmd, args);
}

export type Source = "usb" | "ble" | "demo";

export interface PortInfo {
  name: string;
  description: string;
  likely_insole: boolean;
}
export interface BleDevice {
  id: string;
  name: string;
  rssi: number;
  likely_insole: boolean;
}

const WINDOW_SEC = 8;

export class LiveSide {
  readonly side: Side;
  source: Source | null = null;
  connected = false;
  status = "Не подключена";
  log: string[] = [];
  ped: Pedometer | null = null;
  nCh = 8;
  steps = 0;
  stepTimes: { tOn: number; tOff: number; id: number }[] = [];
  // окно для графика
  t: number[] = [];
  env: number[] = [];
  thr: number[] = [];
  heat: number[] = PADS.map(() => 0);
  delta: number[] = [];
  fps = 0;
  latency = 0; // мс сверх минимальной
  stride = 0;
  private fsCount = 0;
  private fsT = performance.now();
  private tus0: number | null = null;
  private minOffset = Infinity;
  private n = 0;
  recording: number[][] | null = null;
  private heatMax = 50;

  constructor(side: Side) {
    this.side = side;
  }

  reset(fs = 200) {
    this.ped = new Pedometer({ ...store.params, fs }, this.nCh);
    this.steps = 0;
    this.stepTimes = [];
    this.t = [];
    this.env = [];
    this.thr = [];
    this.tus0 = null;
    this.minOffset = Infinity;
    this.n = 0;
  }

  zero() {
    this.ped?.det.resetBaseline();
  }

  addLog(msg: string) {
    this.log.push(`${new Date().toLocaleTimeString("ru-RU")}  ${msg}`);
    if (this.log.length > 200) this.log.shift();
  }

  /** Кадры [t_us, c1…cN]. */
  push(frames: number[][], hostMs: number) {
    if (!frames.length) return;
    const nCh = frames[0].length - 1;
    if (!this.ped || nCh !== this.nCh) {
      this.nCh = nCh;
      this.reset(this.source === "demo" ? demo.fs : 200);
    }
    const ped = this.ped!;
    for (const f of frames) {
      if (this.tus0 == null) this.tus0 = f[0];
      let tus = f[0] - this.tus0;
      if (tus < 0) {
        // стелька перезапустилась — начинаем отсчёт заново
        this.tus0 = f[0];
        tus = 0;
      }
      const t = tus / 1e6;
      const x = f.slice(1);
      const o = ped.update(x);
      this.n++;
      this.t.push(t);
      this.env.push(o.env);
      this.thr.push(o.thr);
      for (const s of o.steps) {
        this.steps++;
        const t0 = this.t[this.t.length - 1] - (this.n - 1 - s[0]) / ped.p.fs;
        const t1 = this.t[this.t.length - 1] - (this.n - 1 - s[1]) / ped.p.fs;
        this.stepTimes.push({ tOn: t0, tOff: t1, id: this.steps });
      }
      if (this.recording) this.recording.push(f);
    }
    // оценка задержки: насколько пачка пришла позже, чем лучшая (минимальная) за сеанс
    const last = frames[frames.length - 1];
    const offset = hostMs - last[0] / 1000;
    if (offset < this.minOffset) this.minOffset = offset;
    const lag = offset - this.minOffset;
    this.latency = this.latency * 0.9 + lag * 0.1;
    // обрезаем окно
    const tEnd = this.t[this.t.length - 1];
    let cut = 0;
    while (cut < this.t.length && this.t[cut] < tEnd - WINDOW_SEC - 1) cut++;
    if (cut > 400) {
      this.t.splice(0, cut);
      this.env.splice(0, cut);
      this.thr.splice(0, cut);
    }
    this.stepTimes = this.stepTimes.filter((s) => s.tOff > tEnd - WINDOW_SEC - 1);
    // тепловая карта по последней разности
    const d = Array.from(ped.det.lastDelta);
    this.delta = d;
    const map = store.map[this.side];
    let mx = 0;
    const raw = PADS.map((_, i) => {
      const ch = map[i];
      const v = ch >= 0 && ch < d.length ? Math.abs(d[ch]) : 0;
      mx = Math.max(mx, v);
      return v;
    });
    this.heatMax = Math.max(40, this.heatMax * 0.985, mx);
    // быстрый подъём, плавный спад — нажатие хорошо видно на карте
    this.heat = this.heat.map((h, i) => Math.max(h * 0.9, Math.min(1, (raw[i] / this.heatMax) * 1.6)));
    const ps = ped.det.periodSec;
    this.stride = ps ?? 0;
    // кадров в секунду
    this.fsCount += frames.length;
    const now = performance.now();
    if (now - this.fsT > 1000) {
      this.fps = (this.fsCount * 1000) / (now - this.fsT);
      this.fsCount = 0;
      this.fsT = now;
    }
  }
}

export const live: Record<Side, LiveSide> = { left: new LiveSide("left"), right: new LiveSide("right") };

type LiveListener = () => void;
const listeners: LiveListener[] = [];
export function onLive(fn: LiveListener) {
  listeners.push(fn);
  return () => listeners.splice(listeners.indexOf(fn), 1);
}
const notify = () => listeners.forEach((l) => l());

let eventsBound = false;
export async function bindDeviceEvents() {
  if (!isTauri || eventsBound) return;
  eventsBound = true;
  const { listen } = await import("@tauri-apps/api/event");
  await listen<{ side: Side; source: Source; host_ms: number; frames: number[][] }>("insole://frames", (e) => {
    const s = live[e.payload.side];
    if (!s) return;
    s.push(e.payload.frames, e.payload.host_ms);
  });
  await listen<{ side: Side; source: Source; connected: boolean; message: string }>("insole://status", (e) => {
    const s = live[e.payload.side];
    if (!s) return;
    s.connected = e.payload.connected;
    s.status = e.payload.message;
    if (e.payload.connected) s.source = e.payload.source;
    s.addLog(e.payload.message);
    notify();
  });
}

export async function listPorts() {
  return invoke<PortInfo[]>("serial_ports");
}

export async function connectUsb(side: Side, port: string, baud: number) {
  const s = live[side];
  await disconnect(side);
  s.source = "usb";
  s.reset(200);
  await invoke("serial_open", { port, baud, side });
  s.connected = true;
  notify();
}

export async function scanBle() {
  return invoke<BleDevice[]>("ble_scan", { seconds: 4 });
}

export async function connectBle(side: Side, id: string): Promise<string | null> {
  const s = live[side];
  await disconnect(side);
  s.source = "ble";
  s.reset(200);
  const reported = await invoke<string | null>("ble_connect", { id, side });
  s.connected = true;
  notify();
  return reported;
}

export async function disconnect(side: Side) {
  const s = live[side];
  if (s.source === "usb") await invoke("serial_close", { side }).catch(() => {});
  if (s.source === "ble") await invoke("ble_disconnect", { side }).catch(() => {});
  if (s.source === "demo") demo.stop(side);
  s.connected = false;
  s.source = null;
  s.status = "Не подключена";
  notify();
}

/** Демо: проигрывает запись в реальном времени, как будто стелька подключена. */
export const demo = {
  fs: 203,
  timers: {} as Partial<Record<Side, number>>,
  start(side: Side, rec: Recording) {
    this.stop(side);
    const s = live[side];
    s.source = "demo";
    s.connected = true;
    s.status = "запись проигрывается по кругу";
    this.fs = rec.fs;
    s.nCh = rec.data.length;
    s.reset(rec.fs);
    let i = 0;
    const t0 = performance.now();
    this.timers[side] = window.setInterval(() => {
      const target = Math.floor(((performance.now() - t0) / 1000) * rec.fs);
      const frames: number[][] = [];
      while (i < target) {
        const k = i % rec.time.length;
        const loop = Math.floor(i / rec.time.length);
        const tus = (rec.time[k] + loop * (rec.time[rec.time.length - 1] + 1 / rec.fs)) * 1e6;
        frames.push([tus, ...rec.data.map((c) => c[k])]);
        i++;
      }
      if (frames.length) s.push(frames, Date.now());
    }, 16);
    notify();
  },
  stop(side: Side) {
    const t = this.timers[side];
    if (t) clearInterval(t);
    delete this.timers[side];
  },
};

/** Сохранить текст в файл: системное окно в приложении, обычная загрузка в браузере. */
export async function saveTextFile(defaultName: string, content: string): Promise<string | null> {
  if (isTauri) {
    const { save } = await import("@tauri-apps/plugin-dialog");
    const path = await save({ defaultPath: defaultName, filters: [{ name: "CSV", extensions: ["csv"] }] });
    if (!path) return null;
    await invoke("save_text", { path, content });
    return path;
  }
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([content], { type: "text/csv" }));
  a.download = defaultName;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  return defaultName;
}
