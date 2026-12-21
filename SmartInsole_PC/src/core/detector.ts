// Адаптивный детектор шага. Перенос lib/core/step_detector.dart из мобильного приложения
// (та же логика, что в прошивке и в Python-эталоне step-detector/detector.py).
//
// Цепочка: медиана 5 → базовая линия (только в покое) → активность Σ|x−base|
// → огибающая EMA → адаптивный порог μ + k·σ (не ниже шумового пола) → гистерезис
// → адаптивный рефрактерный период по периоду ходьбы (автокорреляция огибающей)
// → шагомер: шаги засчитываются после серии из minRun ритмичных шагов.

export interface DetectorParams {
  fs: number; // частота кадров, Гц (для файлов берётся из меток времени)
  k: number; // чувствительность: порог = μ + k·σ (меньше → больше шагов)
  adaptive: boolean; // адаптивный порог или постоянный
  constThreshold: number; // постоянный порог, мВ (если adaptive = false)
  minRun: number; // сколько ритмичных шагов подряд нужно, чтобы начать счёт
  baseTau: number; // постоянная базовой линии, с
  envTau: number; // сглаживание огибающей, с
  statTau: number; // окно статистики порога, с
  hyst: number; // гистерезис отпускания (0..1)
  refrMin: number; // минимальный рефрактерный период, с
  refrMax: number; // максимальный рефрактерный период, с
  refrFrac: number; // доля периода ходьбы для рефрактерного периода
  refrInit: number; // рефрактерный период до оценки ритма, с
  warmup: number; // прогрев в начале записи, с
  floorMult: number; // множитель шумового пола
  tol: number; // допуск ритма (0.45 = ±45 %)
  maxGap: number; // пауза, после которой серия шагов обрывается, с
  medianLen: number; // длина медианного фильтра, отсчётов (нечётная)
  channels: boolean[]; // какие каналы участвуют
}

export const DEFAULT_PARAMS: DetectorParams = {
  fs: 203,
  k: 0.8,
  adaptive: true,
  constThreshold: 60,
  minRun: 4,
  baseTau: 3.0,
  envTau: 0.08,
  statTau: 3.0,
  hyst: 0.3,
  refrMin: 0.4,
  refrMax: 1.5,
  refrFrac: 0.7,
  refrInit: 0.6,
  warmup: 1.0,
  floorMult: 3.0,
  tol: 0.45,
  maxGap: 2.5,
  medianLen: 5,
  channels: [true, true, true, true, true, true, true, true],
};

export const PRESETS: Record<string, Partial<DetectorParams>> = {
  sensitive: { k: 0.6, minRun: 3, tol: 0.5, floorMult: 2.5, hyst: 0.3 },
  balanced: { k: 0.8, minRun: 4, tol: 0.45, floorMult: 3.0, hyst: 0.3 },
  strict: { k: 0.9, minRun: 5, tol: 0.35, floorMult: 3.5, hyst: 0.3 },
};

const alpha = (fs: number, tau: number) => 1 - Math.exp(-1 / (fs * tau));
const DEC = 8;

export interface DetectorOutput {
  event: [number, number] | null; // [индекс начала, индекс конца]
  env: number;
  thr: number;
}

export class StepDetector {
  private readonly ab: number;
  private readonly ae: number;
  private readonly as: number;
  private readonly refrMinN: number;
  private readonly refrMaxN: number;
  private readonly warm: number;
  private readonly ebufMax: number;
  private readonly med: number;

  private buf: Float64Array[] = [];
  private base: Float64Array | null = null;
  env = 0;
  private mu: number | null = null;
  private vr = 0;
  private noise: number | null = null;
  state = 0;
  n = 0;
  private lastOn = -1e9;
  private onAt = 0;
  private ebuf: number[] = [];
  private period: number | null = null;
  thrOn = 0;
  lastDelta: Float64Array;
  private tmp: Float64Array;

  readonly p: DetectorParams;
  readonly nCh: number;

  constructor(p: DetectorParams, nCh: number) {
    this.p = p;
    this.nCh = nCh;
    this.ab = alpha(p.fs, p.baseTau);
    this.ae = alpha(p.fs, p.envTau);
    this.as = alpha(p.fs, p.statTau);
    this.refrMinN = Math.trunc(p.refrMin * p.fs);
    this.refrMaxN = Math.trunc(p.refrMax * p.fs);
    this.warm = Math.trunc(p.warmup * p.fs);
    this.ebufMax = Math.trunc((5 * p.fs) / DEC);
    this.med = Math.max(1, Math.round(p.medianLen) | 1);
    this.lastDelta = new Float64Array(nCh);
    this.tmp = new Float64Array(this.med);
  }

  get periodSec(): number | null {
    return this.period == null ? null : (this.period * DEC) / this.p.fs;
  }

  private refractory(): number {
    if (this.period == null) return Math.trunc(this.p.refrInit * this.p.fs);
    const r = Math.trunc(this.p.refrFrac * this.period * DEC);
    return Math.min(Math.max(r, this.refrMinN), this.refrMaxN);
  }

  private estimatePeriod() {
    const eb = this.ebuf;
    const l = eb.length;
    let mean = 0;
    for (const x of eb) mean += x;
    mean /= l;
    const e = eb.map((x) => x - mean);
    let var0 = 0;
    for (const x of e) var0 += x * x;
    var0 /= l;
    if (Math.sqrt(var0) < 1e-6) return;
    const lo = Math.trunc((0.7 * this.p.fs) / DEC);
    const hi = Math.trunc((2.0 * this.p.fs) / DEC);
    if (hi >= l) return;
    let best = -1e9;
    let bestL = lo;
    for (let lag = lo; lag <= hi; lag++) {
      let s = 0;
      for (let i = 0; i < l - lag; i++) s += e[i] * e[i + lag];
      const ac = s / (l - lag) / (var0 + 1e-9);
      if (ac > best) {
        best = ac;
        bestL = lag;
      }
    }
    if (best > 0.2) this.period = bestL;
  }

  update(x: ArrayLike<number>): DetectorOutput {
    const { p, nCh } = this;
    const row = new Float64Array(nCh);
    for (let c = 0; c < nCh; c++) row[c] = c < x.length ? x[c] : 0;
    this.buf.push(row);
    if (this.buf.length > this.med) this.buf.shift();
    const L = this.buf.length;
    const xm = new Float64Array(nCh);
    const tmp = this.tmp.subarray(0, L);
    for (let c = 0; c < nCh; c++) {
      for (let j = 0; j < L; j++) tmp[j] = this.buf[j][c];
      tmp.sort();
      const m = L >> 1;
      xm[c] = L % 2 === 1 ? tmp[m] : (tmp[m - 1] + tmp[m]) / 2;
    }
    if (this.base == null) this.base = Float64Array.from(xm);
    const base = this.base;
    let act = 0;
    const d = this.lastDelta;
    for (let c = 0; c < nCh; c++) {
      d[c] = xm[c] - base[c];
      if (this.state === 0) base[c] += this.ab * d[c];
      if (p.channels[c] !== false) act += Math.abs(d[c]);
    }
    this.env += this.ae * (act - this.env);
    if (this.mu == null) this.mu = this.env;
    const n = this.n;
    if (n % DEC === 0) {
      this.ebuf.push(this.env);
      if (this.ebuf.length > this.ebufMax) this.ebuf.shift();
      if (n % (DEC * 12) === 0 && this.ebuf.length >= Math.trunc(this.ebufMax / 2)) this.estimatePeriod();
    }
    const aS = Math.max(this.as, 1 / (n + 1));
    this.mu = this.mu + aS * (this.env - this.mu);
    this.vr += aS * ((this.env - this.mu) * (this.env - this.mu) - this.vr);
    if (this.noise == null) {
      this.noise = this.env;
    } else if (this.env < this.noise) {
      this.noise = Math.min(this.noise + (0.02 / p.fs) * this.noise, Math.max(this.env, 1e-3));
    } else {
      this.noise = this.noise + (this.env - this.noise) * 0.0005;
    }
    const on = p.adaptive
      ? Math.max(this.mu + p.k * Math.sqrt(Math.max(this.vr, 0)), p.floorMult * this.noise)
      : p.constThreshold;
    const off = p.adaptive ? this.mu + p.hyst * (on - this.mu) : on * 0.6;
    this.thrOn = on;
    let ev: [number, number] | null = null;
    if (n >= this.warm) {
      if (this.state === 0 && this.env > on && n - this.lastOn > this.refractory()) {
        this.state = 1;
        this.onAt = n;
        this.lastOn = n;
      } else if (this.state === 1 && this.env < off) {
        this.state = 0;
        ev = [this.onAt, n];
      }
    }
    this.n++;
    return { event: ev, env: this.env, thr: on };
  }

  /** «Обнулить датчики»: сбросить базовую линию. */
  resetBaseline() {
    this.base = null;
    this.buf = [];
  }
}

/** Шагомер: засчитывает шаги только после серии из minRun ритмичных шагов. */
export class Pedometer {
  readonly det: StepDetector;
  private readonly maxGapN: number;
  private run: [number, number][] = [];
  walking = false;
  /** Все сырые срабатывания детектора (до проверки ритма) — для отладки и графика. */
  raw: [number, number][] = [];

  readonly p: DetectorParams;

  constructor(p: DetectorParams, nCh: number) {
    this.p = p;
    this.det = new StepDetector(p, nCh);
    this.maxGapN = Math.trunc(p.maxGap * p.fs);
  }

  update(x: ArrayLike<number>): { steps: [number, number][]; env: number; thr: number } {
    const o = this.det.update(x);
    let out: [number, number][] = [];
    const ev = o.event;
    if (ev) {
      this.raw.push(ev);
      const a = ev[0];
      const run = this.run;
      if (run.length && a - run[run.length - 1][0] > this.maxGapN) {
        run.length = 0;
        this.walking = false;
      }
      if (run.length >= 2) {
        const prev = run[run.length - 1][0] - run[run.length - 2][0];
        const cur = a - run[run.length - 1][0];
        if (Math.abs(cur - prev) > this.p.tol * prev && !this.walking) {
          const last = run[run.length - 1];
          run.length = 0;
          run.push(last);
        }
      }
      run.push(ev);
      if (this.walking) out = [ev];
      else if (run.length >= this.p.minRun) {
        this.walking = true;
        out = run.slice();
      }
    }
    return { steps: out, env: o.env, thr: o.thr };
  }
}

export interface Recording {
  name: string;
  time: Float64Array; // секунды от начала
  data: Float32Array[]; // [канал][отсчёт], мВ
  fs: number;
}

export interface StepEvent {
  id: number;
  tOn: number;
  tOff: number;
  peak: number;
  iOn: number;
  iOff: number;
}

export interface DetectionResult {
  steps: StepEvent[];
  rejected: StepEvent[]; // срабатывания, не прошедшие проверку ритма
  env: Float32Array;
  thr: Float32Array;
  periodSec: number | null;
}

export function detectSteps(r: Recording, params: DetectorParams): DetectionResult {
  const p: DetectorParams = { ...params, fs: r.fs };
  const nCh = r.data.length;
  const len = r.time.length;
  const ped = new Pedometer(p, nCh);
  const env = new Float32Array(len);
  const thr = new Float32Array(len);
  const steps: StepEvent[] = [];
  const x = new Float64Array(nCh);
  const mk = (a: number, b: number, id: number): StepEvent => {
    let peak = 0;
    for (let j = a; j <= b && j < len; j++) peak = Math.max(peak, env[j]);
    return { id, iOn: a, iOff: Math.min(b, len - 1), tOn: r.time[a], tOff: r.time[Math.min(b, len - 1)], peak };
  };
  for (let i = 0; i < len; i++) {
    for (let c = 0; c < nCh; c++) x[c] = r.data[c][i];
    const o = ped.update(x);
    env[i] = o.env;
    thr[i] = o.thr;
    for (const ev of o.steps) steps.push(mk(ev[0], ev[1], steps.length + 1));
  }
  const accepted = new Set(steps.map((s) => s.iOn));
  const rejected = ped.raw.filter((e) => !accepted.has(e[0])).map((e, i) => mk(e[0], e[1], i + 1));
  return { steps, rejected, env, thr, periodSec: ped.det.periodSec };
}
