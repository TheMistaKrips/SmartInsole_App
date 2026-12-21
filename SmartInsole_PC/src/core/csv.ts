import type { Recording, StepEvent } from "./detector";

/**
 * Записи стелек: `t_us;c1;...;c8;` (точка с запятой, хвостовая `;`).
 * Также принимаются запятая и табуляция; строка-заголовок пропускается.
 */
export function parseRecordingCsv(text: string, name: string): Recording {
  const times: number[] = [];
  const cols: number[][] = [];
  let t0: number | null = null;
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith("#")) continue;
    const parts = line.split(/[;,\t]/).filter((e) => e.trim() !== "");
    if (parts.length < 2) continue;
    const t = Number(parts[0]);
    if (!Number.isFinite(t)) continue; // заголовок
    if (!cols.length) for (let c = 1; c < parts.length; c++) cols.push([]);
    if (t0 == null) t0 = t;
    times.push((t - t0) / 1e6);
    for (let c = 0; c < cols.length; c++) {
      const v = Number(parts[c + 1]);
      cols[c].push(Number.isFinite(v) ? v : 0);
    }
  }
  if (times.length < 10) throw new Error("В файле нет данных стельки (нужны строки вида t_us;c1;…;c8;)");
  // Частота по медиане интервалов (устойчиво к пропускам кадров).
  const dt: number[] = [];
  for (let i = 1; i < Math.min(times.length, 2000); i++) dt.push(times[i] - times[i - 1]);
  dt.sort((a, b) => a - b);
  const med = dt[dt.length >> 1] || 1 / 200;
  return {
    name,
    time: Float64Array.from(times),
    data: cols.map((c) => Float32Array.from(c)),
    fs: 1 / med,
  };
}

/** Ручная разметка шагов: `step_id;t_on_s;t_off_s;peak_env;confirmed`. */
export function parseStepsCsv(text: string): { tOn: number; tOff: number }[] {
  const out: { tOn: number; tOff: number }[] = [];
  for (const raw of text.split(/\r?\n/)) {
    const p = raw.trim().split(/[;,]/);
    if (p.length < 3) continue;
    const on = Number(p[1]);
    const off = Number(p[2]);
    if (!Number.isFinite(on) || !Number.isFinite(off) || p[1].trim() === "") continue;
    out.push({ tOn: on, tOff: off });
  }
  return out;
}

export function looksLikeStepsCsv(text: string): boolean {
  const first = text.split(/\r?\n/).find((l) => l.trim()) ?? "";
  return /step_id|t_on/i.test(first);
}

export function recordingToCsv(time: number[], rows: number[][]): string {
  let s = "";
  for (let i = 0; i < time.length; i++) s += Math.round(time[i] * 1e6) + ";" + rows[i].map((v) => Math.round(v)).join(";") + ";\n";
  return s;
}

export function stepsToCsv(steps: StepEvent[]): string {
  let s = "step_id;t_on_s;t_off_s;peak_env;confirmed\n";
  steps.forEach((st, i) => (s += `${i + 1};${st.tOn.toFixed(3)};${st.tOff.toFixed(3)};${st.peak.toFixed(1)};1\n`));
  return s;
}

/** Сравнение с разметкой: шаг совпал, если начало отличается не больше чем на tolSec. */
export function compareWithLabels(found: StepEvent[], labels: { tOn: number }[], tolSec = 0.25) {
  const used = new Set<number>();
  let tp = 0;
  for (const l of labels) {
    let best = -1;
    let bd = tolSec;
    found.forEach((f, i) => {
      const d = Math.abs(f.tOn - l.tOn);
      if (!used.has(i) && d <= bd) {
        bd = d;
        best = i;
      }
    });
    if (best >= 0) {
      used.add(best);
      tp++;
    }
  }
  return { tp, fp: found.length - tp, fn: labels.length - tp };
}
