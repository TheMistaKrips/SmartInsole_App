import type { DetectionResult, Recording, StepEvent } from "./detector";

export const median = (a: number[]) => {
  if (!a.length) return 0;
  const s = [...a].sort((x, y) => x - y);
  const m = s.length >> 1;
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};

export interface FootSummary {
  steps: number;
  duration: number;
  stride: number; // медианный интервал между шагами этой ноги, с
  stance: number; // медианная длительность срабатывания, с
  variability: number; // разброс интервалов, %
}

export function footSummary(r: Recording, res: DetectionResult): FootSummary {
  const s = res.steps;
  const gaps: number[] = [];
  for (let i = 1; i < s.length; i++) {
    const g = s[i].tOn - s[i - 1].tOn;
    if (g < 3) gaps.push(g);
  }
  const stride = median(gaps);
  const mean = gaps.reduce((a, b) => a + b, 0) / (gaps.length || 1);
  const sd = Math.sqrt(gaps.reduce((a, b) => a + (b - mean) ** 2, 0) / (gaps.length || 1));
  return {
    steps: s.length,
    duration: r.time[r.time.length - 1] - r.time[0],
    stride,
    stance: median(s.map((e) => e.tOff - e.tOn)),
    variability: mean ? (sd / mean) * 100 : 0,
  };
}

/** Каденс человека, шагов/мин: каждая нога делает шаг раз в stride, обе — вдвое чаще. */
export function cadence(strides: number[]): number {
  const v = strides.filter((x) => x > 0);
  if (!v.length) return 0;
  return (2 * 60) / median(v);
}

/** Средняя активность каналов |x − медиана| — для тепловой карты и проверки каналов. */
export function channelActivity(r: Recording, from = 0, to = r.time.length): number[] {
  return r.data.map((col) => {
    const sample: number[] = [];
    const stepN = Math.max(1, Math.floor(col.length / 2000));
    for (let i = 0; i < col.length; i += stepN) sample.push(col[i]);
    const m = median(sample);
    let s = 0;
    const a = Math.max(0, from);
    const b = Math.min(col.length, to);
    for (let i = a; i < b; i++) s += Math.abs(col[i] - m);
    return b > a ? s / (b - a) : 0;
  });
}

/** Каналы, которые почти не меняются (скорее всего не подключены или повреждены). */
export function silentChannels(act: number[]): boolean[] {
  const ref = Math.max(...act, 1e-9);
  return act.map((a) => a < ref * 0.2);
}

export function indexAt(r: Recording, t: number): number {
  let lo = 0;
  let hi = r.time.length - 1;
  while (lo < hi) {
    const m = (lo + hi) >> 1;
    if (r.time[m] < t) lo = m + 1;
    else hi = m;
  }
  return lo;
}

export function stepIntervals(steps: StepEvent[]): (number | null)[] {
  return steps.map((s, i) => (i ? s.tOn - steps[i - 1].tOn : null));
}
