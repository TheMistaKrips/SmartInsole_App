// Графики на canvas: огибающая активности, адаптивный порог, найденные шаги, каналы.
// Колесо — масштаб по времени, перетаскивание — сдвиг, двойной клик — вся запись.

export interface ChartSeries {
  time: ArrayLike<number>;
  env: ArrayLike<number>;
  thr: ArrayLike<number>;
  steps: { tOn: number; tOff: number; id: number }[];
  rejected?: { tOn: number }[];
  labels?: { tOn: number }[];
  channels?: { data: ArrayLike<number>; color: string; name: string }[];
  color: string;
  length?: number; // для живого графика: сколько отсчётов заполнено
}

export interface ViewRange {
  t0: number;
  t1: number;
}

export class ChartGroup {
  view: ViewRange = { t0: 0, t1: 10 };
  full: ViewRange = { t0: 0, t1: 10 };
  cursor: number | null = null;
  charts: SignalChart[] = [];
  onCursor?: (t: number | null) => void;

  setFull(t0: number, t1: number) {
    this.full = { t0, t1: Math.max(t1, t0 + 0.5) };
    this.view = { ...this.full };
    this.redraw();
  }
  setView(t0: number, t1: number) {
    const span = Math.max(0.3, Math.min(t1 - t0, this.full.t1 - this.full.t0));
    let a = t0;
    if (a < this.full.t0) a = this.full.t0;
    if (a + span > this.full.t1) a = this.full.t1 - span;
    this.view = { t0: a, t1: a + span };
    this.redraw();
  }
  setCursor(t: number | null) {
    this.cursor = t;
    this.redraw();
    this.onCursor?.(t);
  }
  redraw() {
    for (const c of this.charts) c.draw();
  }
}

const css = (name: string) => getComputedStyle(document.documentElement).getPropertyValue(name).trim();

function niceStep(span: number, px: number): number {
  const target = span / Math.max(2, px / 90);
  const p = Math.pow(10, Math.floor(Math.log10(target)));
  for (const m of [1, 2, 5, 10]) if (m * p >= target) return m * p;
  return 10 * p;
}

export class SignalChart {
  readonly canvas: HTMLCanvasElement;
  data: ChartSeries | null = null;
  showChannels = false;
  showThreshold = true;
  private ro: ResizeObserver;
  private drag: { x: number; t0: number; t1: number } | null = null;
  readonly group: ChartGroup;
  readonly interactive: boolean;

  constructor(host: HTMLElement, group: ChartGroup, interactive = true) {
    this.group = group;
    this.interactive = interactive;
    this.canvas = document.createElement("canvas");
    this.canvas.className = "chart-canvas";
    host.appendChild(this.canvas);
    group.charts.push(this);
    this.ro = new ResizeObserver(() => this.draw());
    this.ro.observe(host);
    if (interactive) this.bind();
  }

  destroy() {
    this.ro.disconnect();
    this.group.charts = this.group.charts.filter((c) => c !== this);
    this.canvas.remove();
  }

  private tAt(clientX: number): number {
    const r = this.canvas.getBoundingClientRect();
    const { t0, t1 } = this.group.view;
    const x = (clientX - r.left - PAD_L) / Math.max(1, r.width - PAD_L - PAD_R);
    return t0 + x * (t1 - t0);
  }

  private bind() {
    const c = this.canvas;
    c.addEventListener(
      "wheel",
      (e) => {
        e.preventDefault();
        const g = this.group;
        const t = this.tAt(e.clientX);
        const k = Math.exp(e.deltaY * 0.0015);
        const { t0, t1 } = g.view;
        if (Math.abs(e.deltaX) > Math.abs(e.deltaY)) {
          const dt = (e.deltaX / c.clientWidth) * (t1 - t0);
          g.setView(t0 + dt, t1 + dt);
        } else g.setView(t - (t - t0) * k, t + (t1 - t) * k);
      },
      { passive: false },
    );
    c.addEventListener("pointerdown", (e) => {
      c.setPointerCapture(e.pointerId);
      this.drag = { x: e.clientX, ...this.group.view };
    });
    c.addEventListener("pointermove", (e) => {
      if (this.drag) {
        const dt = ((e.clientX - this.drag.x) / Math.max(1, c.clientWidth - PAD_L - PAD_R)) * (this.drag.t1 - this.drag.t0);
        this.group.setView(this.drag.t0 - dt, this.drag.t1 - dt);
      }
      this.group.setCursor(this.tAt(e.clientX));
    });
    c.addEventListener("pointerup", () => (this.drag = null));
    c.addEventListener("pointerleave", () => {
      if (!this.drag) this.group.setCursor(null);
    });
    c.addEventListener("dblclick", () => this.group.setView(this.group.full.t0, this.group.full.t1));
  }

  draw() {
    const c = this.canvas;
    const host = c.parentElement;
    if (!host) return;
    const dpr = window.devicePixelRatio || 1;
    const W = host.clientWidth;
    const H = host.clientHeight;
    if (W < 10 || H < 10) return;
    if (c.width !== Math.round(W * dpr) || c.height !== Math.round(H * dpr)) {
      c.width = Math.round(W * dpr);
      c.height = Math.round(H * dpr);
      c.style.width = W + "px";
      c.style.height = H + "px";
    }
    const g = c.getContext("2d")!;
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    g.clearRect(0, 0, W, H);
    const text3 = css("--text3");
    const grid = css("--grid");
    const pw = W - PAD_L - PAD_R;
    const ph = H - PAD_T - PAD_B;
    const { t0, t1 } = this.group.view;
    const X = (t: number) => PAD_L + ((t - t0) / (t1 - t0)) * pw;

    // сетка по времени
    g.font = "11px Manrope, system-ui";
    g.fillStyle = text3;
    g.strokeStyle = grid;
    g.lineWidth = 1;
    const st = niceStep(t1 - t0, pw);
    for (let t = Math.ceil(t0 / st) * st; t <= t1; t += st) {
      const x = Math.round(X(t)) + 0.5;
      g.beginPath();
      g.moveTo(x, PAD_T);
      g.lineTo(x, PAD_T + ph);
      g.stroke();
      g.textAlign = "center";
      g.fillText(fmtT(t, st), x, H - 6);
    }
    const d = this.data;
    if (!d) return;
    const n = d.length ?? d.time.length;
    if (n < 2) return;

    // индексы видимой части
    const i0 = Math.max(0, lowerBound(d.time, t0, n) - 1);
    const i1 = Math.min(n - 1, lowerBound(d.time, t1, n) + 1);

    let ymax = 1;
    for (let i = i0; i <= i1; i++) {
      if (d.env[i] > ymax) ymax = d.env[i];
      if (this.showThreshold && d.thr[i] > ymax && d.thr[i] < 1e6) ymax = d.thr[i];
    }
    ymax *= 1.15;
    const Y = (v: number) => PAD_T + ph - (Math.min(v, ymax) / ymax) * ph;

    // ось Y
    g.textAlign = "right";
    const ys = niceStep(ymax, ph * 1.6);
    for (let v = 0; v <= ymax; v += ys) {
      const y = Math.round(Y(v)) + 0.5;
      g.strokeStyle = grid;
      g.beginPath();
      g.moveTo(PAD_L, y);
      g.lineTo(PAD_L + pw, y);
      g.stroke();
      g.fillText(String(Math.round(v)), PAD_L - 6, y + 4);
    }

    // шаги
    g.save();
    g.beginPath();
    g.rect(PAD_L, PAD_T, pw, ph);
    g.clip();
    for (const s of d.steps) {
      if (s.tOff < t0 || s.tOn > t1) continue;
      const x0 = X(s.tOn);
      const x1 = Math.max(X(s.tOff), x0 + 2);
      g.fillStyle = d.color;
      g.globalAlpha = 0.12;
      g.fillRect(x0, PAD_T, x1 - x0, ph);
      g.globalAlpha = 0.9;
      g.fillRect(x0, PAD_T, 2, ph);
      g.globalAlpha = 1;
    }
    // каналы (тонко, каждый в своём масштабе)
    if (this.showChannels && d.channels) {
      for (const ch of d.channels) {
        let mn = Infinity;
        let mx = -Infinity;
        for (let i = i0; i <= i1; i++) {
          const v = ch.data[i];
          if (v < mn) mn = v;
          if (v > mx) mx = v;
        }
        const span = Math.max(mx - mn, 30);
        const mid = (mx + mn) / 2;
        const CY = (v: number) => PAD_T + ph / 2 - ((v - mid) / span) * ph * 0.9;
        g.strokeStyle = ch.color;
        g.globalAlpha = 0.55;
        g.lineWidth = 1;
        polyline(g, d.time, ch.data, i0, i1, X, CY, pw);
      }
      g.globalAlpha = 1;
    }
    // порог
    if (this.showThreshold) {
      g.strokeStyle = text3;
      g.setLineDash([4, 4]);
      g.lineWidth = 1.2;
      polyline(g, d.time, d.thr, i0, i1, X, Y, pw);
      g.setLineDash([]);
    }
    // огибающая
    g.strokeStyle = d.color;
    g.lineWidth = 1.8;
    polyline(g, d.time, d.env, i0, i1, X, Y, pw);

    // отброшенные срабатывания
    if (d.rejected) {
      g.fillStyle = text3;
      for (const r of d.rejected) {
        if (r.tOn < t0 || r.tOn > t1) continue;
        const x = X(r.tOn);
        g.beginPath();
        g.arc(x, PAD_T + 6, 3, 0, Math.PI * 2);
        g.fill();
      }
    }
    // ручная разметка
    if (d.labels) {
      g.fillStyle = css("--text2");
      for (const l of d.labels) {
        if (l.tOn < t0 || l.tOn > t1) continue;
        const x = X(l.tOn);
        g.beginPath();
        g.moveTo(x, PAD_T + ph);
        g.lineTo(x - 4, PAD_T + ph + 7);
        g.lineTo(x + 4, PAD_T + ph + 7);
        g.closePath();
        g.fill();
      }
    }
    // номера шагов
    g.fillStyle = css("--text2");
    g.textAlign = "left";
    g.font = "600 10px Manrope, system-ui";
    const pxPerStep = d.steps.length > 1 ? pw / ((t1 - t0) / Math.max(0.3, (d.steps[d.steps.length - 1].tOn - d.steps[0].tOn) / d.steps.length)) : 99;
    if (pxPerStep > 22) for (const s of d.steps) if (s.tOn >= t0 && s.tOn <= t1) g.fillText(String(s.id), X(s.tOn) + 4, PAD_T + 11);
    g.restore();

    // курсор
    const cur = this.group.cursor;
    if (cur != null && cur >= t0 && cur <= t1) {
      const x = Math.round(X(cur)) + 0.5;
      g.strokeStyle = css("--text");
      g.globalAlpha = 0.35;
      g.lineWidth = 1;
      g.beginPath();
      g.moveTo(x, PAD_T);
      g.lineTo(x, PAD_T + ph);
      g.stroke();
      g.globalAlpha = 1;
    }
  }
}

const PAD_L = 44;
const PAD_R = 12;
const PAD_T = 8;
const PAD_B = 24;

function fmtT(t: number, step: number) {
  if (step >= 60) return `${Math.floor(t / 60)}:${String(Math.round(t % 60)).padStart(2, "0")}`;
  return (step < 1 ? t.toFixed(step < 0.1 ? 2 : 1) : Math.round(t).toString()) + " с";
}

function lowerBound(a: ArrayLike<number>, v: number, n: number) {
  let lo = 0;
  let hi = n;
  while (lo < hi) {
    const m = (lo + hi) >> 1;
    if (a[m] < v) lo = m + 1;
    else hi = m;
  }
  return lo;
}

/** Ломаная с прореживанием min/max по пикселям — быстро даже на длинных записях. */
function polyline(
  g: CanvasRenderingContext2D,
  t: ArrayLike<number>,
  v: ArrayLike<number>,
  i0: number,
  i1: number,
  X: (t: number) => number,
  Y: (v: number) => number,
  pw: number,
) {
  g.beginPath();
  const n = i1 - i0 + 1;
  if (n <= pw * 2) {
    for (let i = i0; i <= i1; i++) {
      const x = X(t[i]);
      const y = Y(v[i]);
      if (i === i0) g.moveTo(x, y);
      else g.lineTo(x, y);
    }
  } else {
    let col = -1;
    let mn = 0;
    let mx = 0;
    let first = true;
    for (let i = i0; i <= i1; i++) {
      const x = Math.floor(X(t[i]));
      if (x !== col) {
        if (col >= 0) {
          if (first) {
            g.moveTo(col, Y(mn));
            first = false;
          } else g.lineTo(col, Y(mn));
          g.lineTo(col, Y(mx));
        }
        col = x;
        mn = mx = v[i];
      } else {
        if (v[i] < mn) mn = v[i];
        if (v[i] > mx) mx = v[i];
      }
    }
  }
  g.stroke();
}
