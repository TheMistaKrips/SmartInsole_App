import { compareWithLabels, looksLikeStepsCsv, parseRecordingCsv, parseStepsCsv, stepsToCsv } from "../core/csv";
import { DEFAULT_PARAMS, PRESETS, type DetectorParams } from "../core/detector";
import { saveTextFile } from "../core/device";
import { PADS, SIDE_NAME, SIDES, type Side } from "../core/layout";
import { cadence, channelActivity, footSummary, indexAt, stepIntervals } from "../core/stats";
import { store } from "../core/store";
import { ChartGroup, SignalChart } from "../ui/chart";
import { footSvg } from "../ui/foot";
import { icon } from "../ui/icons";
import { toast } from "../ui/toast";

const CH_COLORS = ["#7B61FF", "#34C759", "#FF9F0A", "#FF375F", "#0A84FF", "#BF5AF2", "#30B0C7", "#A2A2AA"];
const sideColor = (s: Side) => getComputedStyle(document.documentElement).getPropertyValue(s === "left" ? "--left" : "--right").trim();

interface SliderDef {
  key: keyof DetectorParams;
  label: string;
  hint: string;
  min: number;
  max: number;
  step: number;
  fmt: (v: number) => string;
  advanced?: boolean;
}

const SLIDERS: SliderDef[] = [
  { key: "k", label: "Порог срабатывания", hint: "Меньше — ловит слабые шаги, больше — игнорирует помехи", min: 0.2, max: 2.5, step: 0.05, fmt: (v) => `μ + ${v.toFixed(2)}σ` },
  { key: "minRun", label: "Шагов для начала счёта", hint: "Сколько ритмичных шагов подряд нужно, чтобы поверить, что человек идёт", min: 1, max: 8, step: 1, fmt: (v) => `${v}` },
  { key: "tol", label: "Допуск ритма", hint: "Насколько может меняться интервал между шагами в начале серии", min: 0.1, max: 0.9, step: 0.05, fmt: (v) => `±${Math.round(v * 100)} %` },
  { key: "floorMult", label: "Шумовой пол", hint: "Порог не опускается ниже шума покоя × это число", min: 1, max: 8, step: 0.1, fmt: (v) => `× ${v.toFixed(1)}` },
  { key: "refrMin", label: "Мин. интервал между шагами", hint: "Защита от двойного счёта одного шага", min: 0.15, max: 1, step: 0.05, fmt: (v) => `${v.toFixed(2)} с`, advanced: true },
  { key: "refrMax", label: "Макс. рефрактерный период", hint: "Верхняя граница паузы после шага при медленной ходьбе", min: 0.6, max: 3, step: 0.1, fmt: (v) => `${v.toFixed(1)} с`, advanced: true },
  { key: "envTau", label: "Сглаживание сигнала", hint: "Больше — плавнее огибающая, но шаги размываются", min: 0.02, max: 0.25, step: 0.01, fmt: (v) => `${Math.round(v * 1000)} мс`, advanced: true },
  { key: "hyst", label: "Гистерезис отпускания", hint: "Когда считать, что нога оторвалась: доля пути от среднего к порогу", min: 0.05, max: 0.9, step: 0.05, fmt: (v) => v.toFixed(2), advanced: true },
  { key: "statTau", label: "Окно адаптации порога", hint: "За сколько секунд порог подстраивается под силу шагов", min: 0.5, max: 10, step: 0.5, fmt: (v) => `${v.toFixed(1)} с`, advanced: true },
  { key: "maxGap", label: "Пауза, обрывающая серию", hint: "После такой паузы снова нужно набрать серию шагов", min: 1, max: 6, step: 0.1, fmt: (v) => `${v.toFixed(1)} с`, advanced: true },
  { key: "warmup", label: "Прогрев в начале", hint: "Первые секунды записи не считаются, пока детектор настраивается", min: 0, max: 4, step: 0.1, fmt: (v) => `${v.toFixed(1)} с`, advanced: true },
  { key: "medianLen", label: "Медианный фильтр", hint: "Убирает одиночные выбросы датчиков", min: 1, max: 15, step: 2, fmt: (v) => `${v} отсч.`, advanced: true },
];

export function mountAnalysis(root: HTMLElement) {
  root.innerHTML = `
  <div class="page analysis">
    <header class="page-head">
      <div>
        <h1>Анализ записи</h1>
        <p class="muted">Загрузите CSV левой и правой стельки — программа найдёт шаги адаптивным алгоритмом.</p>
      </div>
      <div class="head-actions">
        <button class="btn ghost" id="btn-example">${icon("play", 16)}Открыть пример</button>
        <button class="btn ghost" id="btn-pair">${icon("folder", 16)}Выбрать несколько файлов</button>
      </div>
    </header>
    <div class="grid-main">
      <div class="col-main">
        <div class="uploads" id="uploads"></div>
        <div class="card summary" id="summary"></div>
        <div class="card charts">
          <div class="card-head">
            <h3>${icon("activity", 18)}Сигнал и найденные шаги</h3>
            <div class="toggles">
              <label class="switch"><input type="checkbox" id="tg-ch"/><span></span>Каналы</label>
              <label class="switch"><input type="checkbox" id="tg-thr" checked/><span></span>Порог</label>
              <button class="btn icon ghost" id="btn-fit" title="Вся запись">${icon("maximize", 16)}</button>
            </div>
          </div>
          <div id="charts"></div>
          <div class="legend muted">
            <span><i class="lg-line"></i>Огибающая активности</span>
            <span><i class="lg-dash"></i>Адаптивный порог</span>
            <span><i class="lg-box"></i>Найденный шаг</span>
            <span><i class="lg-dot"></i>Отброшено (не в ритме)</span>
            <span><i class="lg-tri"></i>Разметка</span>
            <span class="hint">Колесо — масштаб, перетаскивание — сдвиг, двойной клик — вся запись</span>
          </div>
        </div>
        <div class="card" id="steps-card"></div>
      </div>
      <aside class="col-side">
        <div class="card feet-card">
          <div class="card-head"><h3>${icon("footprints", 18)}Нагрузка датчиков</h3><span class="muted small" id="feet-when">за всю запись</span></div>
          <div class="feet" id="feet"></div>
        </div>
        <div class="card settings" id="settings"></div>
      </aside>
    </div>
    <input type="file" id="file-any" accept=".csv,.txt" multiple hidden />
  </div>`;

  const $ = <T extends HTMLElement>(sel: string) => root.querySelector(sel) as T;
  const group = new ChartGroup();
  const charts: Partial<Record<Side, SignalChart>> = {};
  let cursor: number | null = null;
  let pickSide: Side | null = null;
  const fileInput = $("#file-any") as HTMLInputElement;

  // ---------- загрузка ----------
  async function loadFiles(files: File[], side: Side | null) {
    for (const f of files) {
      const text = await f.text();
      const lower = f.name.toLowerCase();
      const s: Side = side ?? (/(_left|_l)(_steps)?\.csv$/.test(lower) || /left|лев/.test(lower) ? "left" : /(_right|_r)(_steps)?\.csv$/.test(lower) || /right|прав/.test(lower) ? "right" : store.files.left ? "right" : "left");
      try {
        if (looksLikeStepsCsv(text)) {
          if (!store.files[s]) {
            toast(`Сначала загрузите запись для ноги «${SIDE_NAME[s]}», потом разметку`, "warn");
            continue;
          }
          store.setLabels(s, parseStepsCsv(text), f.name);
          toast(`Разметка ${f.name} → ${SIDE_NAME[s].toLowerCase()}`, "ok");
        } else {
          store.setFile(s, { rec: parseRecordingCsv(text, f.name) });
          toast(`${f.name} → ${SIDE_NAME[s].toLowerCase()} нога`, "ok");
        }
      } catch (e) {
        toast(`${f.name}: ${(e as Error).message}`, "err");
      }
    }
    resetView();
  }

  fileInput.addEventListener("change", () => {
    const files = Array.from(fileInput.files ?? []);
    fileInput.value = "";
    loadFiles(files, pickSide);
  });
  $("#btn-pair").addEventListener("click", () => {
    pickSide = null;
    fileInput.click();
  });
  $("#btn-example").addEventListener("click", async () => {
    const base = "/examples/measurement_13_10_13_18_07";
    for (const s of SIDES) {
      const [csv, steps] = await Promise.all([fetch(`${base}_${s}.csv`).then((r) => r.text()), fetch(`${base}_${s}_steps.csv`).then((r) => r.text())]);
      store.setFile(s, { rec: parseRecordingCsv(csv, `measurement_13_10_13_18_07_${s}.csv`) });
      store.setLabels(s, parseStepsCsv(steps), `measurement_13_10_13_18_07_${s}_steps.csv`);
    }
    resetView();
    const n = SIDES.reduce((a, s) => a + (store.files[s]?.labels?.length ?? 0), 0);
    toast(`Открыт пример: ${n} шагов по разметке`, "ok");
  });

  function renderUploads() {
    $("#uploads").innerHTML = SIDES.map((s) => {
      const f = store.files[s];
      const res = store.results[s];
      if (!f)
        return `<div class="upload empty" data-side="${s}">
          <div class="up-icon ${s}">${icon("upload", 22)}</div>
          <div class="up-text"><b>${SIDE_NAME[s]} нога</b><span class="muted">Перетащите CSV сюда или нажмите, чтобы выбрать</span></div>
          <button class="btn primary" data-pick="${s}">${icon("file", 16)}Загрузить CSV</button>
        </div>`;
      const r = f.rec;
      const dur = r.time[r.time.length - 1];
      return `<div class="upload" data-side="${s}">
        <div class="up-icon ${s} filled">${icon("footprints", 22)}</div>
        <div class="up-text">
          <b>${SIDE_NAME[s]} нога <span class="badge ${s}">${res?.steps.length ?? 0} шагов</span></b>
          <span class="muted file-name" title="${esc(r.name)}">${esc(r.name)}</span>
          <span class="muted small">${fmtDur(dur)} · ${r.fs.toFixed(0)} Гц · ${r.data.length} каналов${f.labels ? ` · разметка: ${f.labels.length} шагов` : ""}</span>
        </div>
        <div class="up-actions">
          <button class="btn icon ghost" data-pick="${s}" title="Заменить файл или добавить разметку *_steps.csv">${icon("refresh", 16)}</button>
          <button class="btn icon ghost" data-clear="${s}" title="Убрать">${icon("x", 16)}</button>
        </div>
      </div>`;
    }).join("");
    root.querySelectorAll<HTMLElement>("[data-pick]").forEach((b) =>
      b.addEventListener("click", (e) => {
        e.stopPropagation();
        pickSide = b.dataset.pick as Side;
        fileInput.click();
      }),
    );
    root.querySelectorAll<HTMLElement>("[data-clear]").forEach((b) =>
      b.addEventListener("click", (e) => {
        e.stopPropagation();
        store.setFile(b.dataset.clear as Side, undefined);
        resetView();
      }),
    );
    root.querySelectorAll<HTMLElement>(".upload").forEach((el) => {
      const s = el.dataset.side as Side;
      if (el.classList.contains("empty"))
        el.addEventListener("click", () => {
          pickSide = s;
          fileInput.click();
        });
      el.addEventListener("dragover", (e) => {
        e.preventDefault();
        el.classList.add("drag");
      });
      el.addEventListener("dragleave", () => el.classList.remove("drag"));
      el.addEventListener("drop", (e) => {
        e.preventDefault();
        el.classList.remove("drag");
        loadFiles(Array.from(e.dataTransfer?.files ?? []), s);
      });
    });
  }

  // ---------- итог ----------
  function renderSummary() {
    const sides = SIDES.filter((s) => store.files[s]);
    if (!sides.length) {
      $("#summary").innerHTML = `<div class="empty-state">${icon("footprints", 28)}<div><b>Пока нет данных</b><p class="muted">Загрузите запись хотя бы одной стельки или откройте пример.</p></div></div>`;
      return;
    }
    const sums = sides.map((s) => ({ s, sum: footSummary(store.files[s]!.rec, store.results[s]!) }));
    const total = sums.reduce((a, b) => a + b.sum.steps, 0);
    const cad = cadence(sums.map((x) => x.sum.stride));
    const dur = Math.max(...sums.map((x) => x.sum.duration));
    let labelsHtml = "";
    const withLabels = sides.filter((s) => store.files[s]!.labels);
    if (withLabels.length) {
      let tp = 0;
      let fp = 0;
      let fn = 0;
      for (const s of withLabels) {
        const c = compareWithLabels(store.results[s]!.steps, store.files[s]!.labels!);
        tp += c.tp;
        fp += c.fp;
        fn += c.fn;
      }
      const lab = tp + fn;
      labelsHtml = `<div class="metric"><span class="m-label">${icon("target", 15)}Совпало с разметкой</span><span class="m-val">${tp}<small> из ${lab}</small></span><span class="m-sub">${fp ? `лишних ${fp}` : "лишних нет"}${fn ? ` · пропущено ${fn}` : ""}</span></div>`;
    }
    const bal = sums.length === 2 && total ? Math.round((sums[0].sum.steps / total) * 100) : null;
    $("#summary").innerHTML = `
      <div class="total">
        <span class="m-label">${icon("footprints", 15)}Шагов найдено</span>
        <span class="big-num">${total}</span>
        <div class="split">${sums.map((x) => `<span class="pill ${x.s}"><i></i>${SIDE_NAME[x.s]}: <b>${x.sum.steps}</b></span>`).join("")}</div>
      </div>
      <div class="metrics">
        <div class="metric"><span class="m-label">${icon("gauge", 15)}Каденс</span><span class="m-val">${cad ? Math.round(cad) : "—"}<small> шаг/мин</small></span><span class="m-sub">по ритму каждой ноги</span></div>
        <div class="metric"><span class="m-label">${icon("timer", 15)}Длительность</span><span class="m-val">${fmtDur(dur)}</span><span class="m-sub">${sums.map((x) => `${x.s === "left" ? "Л" : "П"} ${x.sum.stride ? x.sum.stride.toFixed(2) + " с/цикл" : "—"}`).join(" · ")}</span></div>
        <div class="metric"><span class="m-label">${icon("scale", 15)}Баланс Л / П</span><span class="m-val">${bal == null ? "—" : `${bal}<small> / ${100 - bal}</small>`}</span><span class="m-sub">${sums.map((x) => `${x.s === "left" ? "Л" : "П"} разброс ${x.sum.variability.toFixed(0)} %`).join(" · ")}</span></div>
        ${labelsHtml}
      </div>`;
  }

  // ---------- графики ----------
  function renderCharts() {
    const host = $("#charts");
    for (const s of SIDES) {
      const f = store.files[s];
      const res = store.results[s];
      let wrap = host.querySelector<HTMLElement>(`.chart-wrap[data-side="${s}"]`);
      if (!f || !res) {
        if (wrap) {
          charts[s]?.destroy();
          delete charts[s];
          wrap.remove();
        }
        continue;
      }
      if (!wrap) {
        wrap = document.createElement("div");
        wrap.className = "chart-wrap";
        wrap.dataset.side = s;
        wrap.innerHTML = `<div class="chart-label"><span class="dot ${s}"></span>${SIDE_NAME[s]}<span class="muted small" data-cnt></span></div><div class="chart-host"></div>`;
        if (s === "left") host.prepend(wrap);
        else host.append(wrap);
        charts[s] = new SignalChart(wrap.querySelector(".chart-host")!, group);
      }
      wrap.querySelector("[data-cnt]")!.textContent = ` · ${res.steps.length} шагов${res.rejected.length ? ` · отброшено ${res.rejected.length}` : ""}`;
      const ch = charts[s]!;
      const map = store.map[s];
      ch.data = {
        time: f.rec.time,
        env: res.env,
        thr: res.thr,
        steps: res.steps,
        rejected: res.rejected,
        labels: f.labels,
        color: sideColor(s),
        channels: f.rec.data.map((d, i) => {
          const pad = map.indexOf(i);
          return { data: d, color: CH_COLORS[i % 8], name: pad >= 0 ? PADS[pad].label : `c${i + 1}` };
        }),
      };
      ch.showChannels = ($("#tg-ch") as HTMLInputElement).checked;
      ch.showThreshold = ($("#tg-thr") as HTMLInputElement).checked;
    }
    const empty = !Object.keys(charts).length;
    host.classList.toggle("is-empty", empty);
    if (empty) host.innerHTML = `<div class="chart-empty muted">Здесь появится график после загрузки файла</div>`;
    else host.querySelector(".chart-empty")?.remove();
    group.redraw();
  }

  function resetView() {
    const recs = SIDES.map((s) => store.files[s]?.rec).filter(Boolean);
    const t1 = Math.max(10, ...recs.map((r) => r!.time[r!.time.length - 1]));
    group.setFull(0, t1);
  }

  $("#tg-ch").addEventListener("change", (e) => {
    for (const c of Object.values(charts)) c!.showChannels = (e.target as HTMLInputElement).checked;
    group.redraw();
  });
  $("#tg-thr").addEventListener("change", (e) => {
    for (const c of Object.values(charts)) c!.showThreshold = (e.target as HTMLInputElement).checked;
    group.redraw();
  });
  $("#btn-fit").addEventListener("click", () => group.setView(group.full.t0, group.full.t1));

  // ---------- стопы ----------
  let feetRaf = 0;
  function renderFeet() {
    cancelAnimationFrame(feetRaf);
    feetRaf = requestAnimationFrame(() => {
      const html = SIDES.map((s) => {
        const f = store.files[s];
        if (!f) return footSvg({ side: s, heat: PADS.map(() => 0) });
        const r = f.rec;
        let act: number[];
        if (cursor != null) {
          const i = indexAt(r, cursor);
          const w = Math.round(r.fs * 0.08);
          act = channelActivity(r, i - w, i + w);
        } else act = channelActivity(r);
        const map = store.map[s];
        const vals = PADS.map((_, i) => (map[i] >= 0 && map[i] < act.length ? act[map[i]] : 0));
        const ref = cursor != null ? Math.max(60, ...channelActivity(r).map((a) => a * 4)) : Math.max(...vals, 1e-6);
        return footSvg({ side: s, heat: vals.map((v) => Math.min(1, v / ref)), sub: PADS.map((_, i) => (map[i] >= 0 ? `c${map[i] + 1}` : "—")) });
      }).join("");
      $("#feet").innerHTML = html;
      $("#feet-when").textContent = cursor != null ? `в момент ${cursor.toFixed(2)} с` : "за всю запись";
    });
  }
  group.onCursor = (t) => {
    cursor = t;
    renderFeet();
  };

  // ---------- таблица шагов ----------
  let tableSide: Side = "left";
  function renderSteps() {
    const sides = SIDES.filter((s) => store.results[s]);
    const card = $("#steps-card");
    if (!sides.length) {
      card.style.display = "none";
      return;
    }
    card.style.display = "";
    if (!sides.includes(tableSide)) tableSide = sides[0];
    const res = store.results[tableSide]!;
    const iv = stepIntervals(res.steps);
    card.innerHTML = `
      <div class="card-head">
        <h3>${icon("table", 18)}Шаги</h3>
        <div class="seg small">${sides.map((s) => `<button class="${s === tableSide ? "on" : ""}" data-tab="${s}">${SIDE_NAME[s]} · ${store.results[s]!.steps.length}</button>`).join("")}</div>
        <button class="btn ghost" id="btn-export">${icon("download", 16)}Сохранить CSV</button>
      </div>
      <div class="table-wrap"><table>
        <thead><tr><th>№</th><th>Начало, с</th><th>Конец, с</th><th>Опора, с</th><th>Интервал, с</th><th>Пик</th></tr></thead>
        <tbody>${res.steps.map((s, i) => `<tr data-t="${s.tOn}"><td>${s.id}</td><td>${s.tOn.toFixed(2)}</td><td>${s.tOff.toFixed(2)}</td><td>${(s.tOff - s.tOn).toFixed(2)}</td><td>${iv[i] == null ? "—" : iv[i]!.toFixed(2)}</td><td>${s.peak.toFixed(0)}</td></tr>`).join("") || `<tr><td colspan="6" class="muted">Шаги не найдены. Попробуйте пресет «Чувствительно».</td></tr>`}</tbody>
      </table></div>`;
    card.querySelectorAll<HTMLElement>("[data-tab]").forEach((b) =>
      b.addEventListener("click", () => {
        tableSide = b.dataset.tab as Side;
        renderSteps();
      }),
    );
    card.querySelectorAll<HTMLElement>("tr[data-t]").forEach((tr) =>
      tr.addEventListener("click", () => {
        const t = Number(tr.dataset.t);
        group.setView(t - 2, t + 3);
        group.setCursor(t);
      }),
    );
    card.querySelector("#btn-export")!.addEventListener("click", async () => {
      const f = store.files[tableSide]!;
      const name = f.rec.name.replace(/\.csv$/i, "") + "_steps.csv";
      const p = await saveTextFile(name, stepsToCsv(res.steps)).catch((e) => toast(String(e), "err"));
      if (p) toast(`Сохранено: ${p}`, "ok");
    });
  }

  // ---------- настройки ----------
  let showAdvanced = false;
  function renderSettings() {
    const p = store.params;
    const preset = Object.entries(PRESETS).find(([, v]) => Object.entries(v).every(([k, val]) => (p as any)[k] === val))?.[0];
    const sl = (d: SliderDef) => {
      const v = p[d.key] as number;
      return `<div class="slider">
        <div class="sl-top"><span>${d.label}</span><b data-val="${d.key}">${d.fmt(v)}</b></div>
        <input type="range" min="${d.min}" max="${d.max}" step="${d.step}" value="${v}" data-key="${d.key}" />
        <div class="sl-hint">${d.hint}</div>
      </div>`;
    };
    $("#settings").innerHTML = `
      <div class="card-head"><h3>${icon("sliders", 18)}Точность алгоритма</h3>
        <button class="btn icon ghost" id="btn-reset" title="Сбросить к стандартным">${icon("reset", 16)}</button></div>
      <div class="seg full" id="presets">
        <button data-preset="sensitive" class="${preset === "sensitive" ? "on" : ""}">Чувствительно</button>
        <button data-preset="balanced" class="${preset === "balanced" ? "on" : ""}">Сбалансировано</button>
        <button data-preset="strict" class="${preset === "strict" ? "on" : ""}">Строго</button>
      </div>
      <label class="switch row"><input type="checkbox" id="adaptive" ${p.adaptive ? "checked" : ""}/><span></span>
        <div><b>Адаптивный порог</b><div class="sl-hint">Порог сам подстраивается под силу шагов и шум датчиков</div></div></label>
      ${p.adaptive ? sl(SLIDERS[0]) : `<div class="slider"><div class="sl-top"><span>Постоянный порог</span><b data-val="constThreshold">${p.constThreshold.toFixed(0)} мВ</b></div>
        <input type="range" min="5" max="600" step="5" value="${p.constThreshold}" data-key="constThreshold"/><div class="sl-hint">Огибающая выше этого значения — шаг</div></div>`}
      ${SLIDERS.slice(1, 4).map(sl).join("")}
      <div class="channels">
        <div class="sl-top"><span>Каналы в расчёте</span></div>
        <div class="chips">${Array.from({ length: 8 }, (_, i) => `<button class="chip ${p.channels[i] !== false ? "on" : ""}" data-ch="${i}"><i style="background:${CH_COLORS[i]}"></i>c${i + 1}</button>`).join("")}</div>
        <div class="sl-hint">Отключите шумный или неподключённый датчик</div>
      </div>
      <button class="btn ghost full" id="btn-adv">${icon("layers", 16)}${showAdvanced ? "Скрыть" : "Показать"} тонкие настройки</button>
      ${showAdvanced ? `<div class="advanced">${SLIDERS.filter((d) => d.advanced).map(sl).join("")}</div>` : ""}`;
    const box = $("#settings");
    box.querySelectorAll<HTMLInputElement>("input[type=range]").forEach((inp) =>
      inp.addEventListener("input", () => {
        const key = inp.dataset.key as keyof DetectorParams;
        const v = Number(inp.value);
        const def = SLIDERS.find((d) => d.key === key);
        box.querySelector(`[data-val="${key}"]`)!.textContent = def ? def.fmt(v) : `${v.toFixed(0)} мВ`;
        store.setParams({ [key]: v } as Partial<DetectorParams>);
      }),
    );
    box.querySelector("#adaptive")!.addEventListener("change", (e) => {
      store.setParams({ adaptive: (e.target as HTMLInputElement).checked }, true);
      renderSettings();
    });
    box.querySelectorAll<HTMLElement>("[data-preset]").forEach((b) =>
      b.addEventListener("click", () => {
        store.setParams({ ...PRESETS[b.dataset.preset!] }, true);
        renderSettings();
      }),
    );
    box.querySelectorAll<HTMLElement>("[data-ch]").forEach((b) =>
      b.addEventListener("click", () => {
        const ch = store.params.channels.slice();
        const i = Number(b.dataset.ch);
        ch[i] = ch[i] === false;
        store.setParams({ channels: ch }, true);
        renderSettings();
      }),
    );
    box.querySelector("#btn-adv")!.addEventListener("click", () => {
      showAdvanced = !showAdvanced;
      renderSettings();
    });
    box.querySelector("#btn-reset")!.addEventListener("click", () => {
      store.setParams({ ...structuredClone(DEFAULT_PARAMS) }, true);
      renderSettings();
      toast("Настройки сброшены", "ok");
    });
  }

  function renderAll() {
    renderUploads();
    renderSummary();
    renderCharts();
    renderFeet();
    renderSteps();
  }

  const off = store.on((what) => {
    if (what === "results" || what === "map") renderAll();
  });
  renderSettings();
  renderAll();
  if (Object.keys(store.files).length) resetView();
  return () => {
    off();
    for (const c of Object.values(charts)) c!.destroy();
  };
}

function fmtDur(s: number) {
  const m = Math.floor(s / 60);
  const sec = Math.round(s % 60);
  return m ? `${m} мин ${sec} с` : `${(Math.round(s * 10) / 10).toString().replace(".", ",")} с`;
}

export function esc(s: string) {
  return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);
}
