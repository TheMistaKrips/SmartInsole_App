import { live, onLive } from "../core/device";
import { DEFAULT_MAP, PADS, SIDE_NAME, SIDES, type Side } from "../core/layout";
import { channelActivity, silentChannels } from "../core/stats";
import { store } from "../core/store";
import { footSvg } from "../ui/foot";
import { icon } from "../ui/icons";
import { toast } from "../ui/toast";

export function mountSensors(root: HTMLElement) {
  let side: Side = "left";
  let wizard: { side: Side; pad: number; acc: number[]; started: number; result: number[] } | null = null;

  root.innerHTML = `
  <div class="page sensors">
    <header class="page-head">
      <div>
        <h1>Датчики стельки</h1>
        <p class="muted">7 датчиков, как на стельке: 3 в носке, 2 в середине стопы, 2 в пятке. Здесь задаётся, какой канал CSV к какому датчику подключён.</p>
      </div>
      <div class="seg" id="side-seg"></div>
    </header>
    <div class="sensors-grid">
      <div class="card big-foot" id="big-foot"></div>
      <div class="col">
        <div class="card" id="map-card"></div>
        <div class="card" id="act-card"></div>
        <div class="card" id="wiz-card"></div>
      </div>
    </div>
  </div>`;
  const $ = <T extends HTMLElement>(s: string) => root.querySelector(s) as T;

  function render() {
    $("#side-seg").innerHTML = SIDES.map((s) => `<button class="${s === side ? "on" : ""}" data-s="${s}">${SIDE_NAME[s]}</button>`).join("");
    root.querySelectorAll<HTMLElement>("[data-s]").forEach((b) =>
      b.addEventListener("click", () => {
        side = b.dataset.s as Side;
        render();
      }),
    );
    const map = store.map[side];
    const f = store.files[side];
    const act = f ? channelActivity(f.rec) : null;
    const maxAct = act ? Math.max(...act, 1e-6) : 1;
    const heat = act ? PADS.map((_, i) => (map[i] >= 0 && map[i] < act.length ? act[map[i]] / maxAct : 0)) : PADS.map(() => 0.35);
    $("#big-foot").innerHTML = `
      ${footSvg({ side, heat: wizard && wizard.side === side ? PADS.map((_, i) => (i === wizard!.pad ? 1 : 0.08)) : heat, sub: PADS.map((_, i) => (map[i] >= 0 ? `c${map[i] + 1}` : "—")), highlight: wizard?.pad ?? null })}
      <div class="zones muted small">Вид сверху: носок вверху, пятка внизу. Д1–Д3 — носок, Д4–Д5 — середина, Д6–Д7 — пятка.</div>`;

    $("#map-card").innerHTML = `
      <div class="card-head"><h3>${icon("cpu", 18)}Каналы → датчики · ${SIDE_NAME[side].toLowerCase()}</h3>
        <button class="btn ghost" id="map-reset">${icon("reset", 16)}По умолчанию</button></div>
      <table class="map-table"><thead><tr><th>Датчик</th><th>Где</th><th>Канал CSV</th></tr></thead><tbody>
      ${PADS.map((p, i) => `<tr><td><b>${p.label}</b></td><td class="muted">${p.zone}</td><td><select data-pad="${i}">
          <option value="-1" ${map[i] === -1 ? "selected" : ""}>не подключён</option>
          ${Array.from({ length: 8 }, (_, c) => `<option value="${c}" ${map[i] === c ? "selected" : ""}>c${c + 1}</option>`).join("")}
        </select></td></tr>`).join("")}
      </tbody></table>
      <p class="sl-hint">Раскладка хранится отдельно для левой и правой стельки и используется на картах стоп. На подсчёт шагов не влияет: он идёт по сумме всех включённых каналов.</p>`;
    root.querySelectorAll<HTMLSelectElement>("select[data-pad]").forEach((sel) =>
      sel.addEventListener("change", () => {
        const m = structuredClone(store.map);
        m[side][Number(sel.dataset.pad)] = Number(sel.value);
        store.setMap(m);
        render();
      }),
    );
    $("#map-reset").addEventListener("click", () => {
      const m = structuredClone(store.map);
      m[side] = DEFAULT_MAP[side].slice();
      store.setMap(m);
      render();
    });

    if (act) {
      const silent = silentChannels(act);
      $("#act-card").innerHTML = `
        <div class="card-head"><h3>${icon("activity", 18)}Активность каналов в файле</h3><span class="muted small">${f!.rec.name}</span></div>
        <div class="bars">${act.map((a, c) => {
          const pad = map.indexOf(c);
          return `<div class="bar-row"><span class="bar-name">c${c + 1}</span><div class="bar"><i style="width:${(a / maxAct) * 100}%"></i></div><span class="bar-val">${a.toFixed(1)} мВ</span><span class="bar-tag ${silent[c] ? "warn" : ""}">${silent[c] ? "слабый сигнал" : pad >= 0 ? PADS[pad].label : "не назначен"}</span></div>`;
        }).join("")}</div>
        <p class="sl-hint">Канал со «слабым сигналом» почти не меняется при ходьбе: скорее всего, он не подключён (на записях команды это c8) или датчик повреждён.</p>`;
    } else
      $("#act-card").innerHTML = `<div class="card-head"><h3>${icon("activity", 18)}Активность каналов</h3></div><p class="muted">Загрузите CSV ${side === "left" ? "левой" : "правой"} ноги на экране «Анализ», и здесь появится, какие каналы реально работают.</p>`;

    const L = live[side];
    $("#wiz-card").innerHTML = `
      <div class="card-head"><h3>${icon("wand", 18)}Определить порядок нажатием</h3></div>
      ${
        wizard && wizard.side === side
          ? `<div class="wizard-step"><div class="big-label">${PADS[wizard.pad].label}</div>
              <div><b>Нажмите пальцем на датчик ${PADS[wizard.pad].label}</b><div class="muted">${PADS[wizard.pad].zone}. Подержите 2–3 секунды, нажимая и отпуская.</div>
              <div class="progress"><i id="wiz-prog"></i></div></div></div>
             <div class="form-row"><button class="btn ghost" id="wiz-skip">Пропустить</button><button class="btn ghost" id="wiz-cancel">Отмена</button></div>`
          : `<p class="muted">Подключите ${side === "left" ? "левую" : "правую"} стельку на экране «Стелька» (USB или Bluetooth), снимите её с ноги и нажимайте на датчики по очереди. Программа сама поймёт, какой канал откликается.</p>
             <button class="btn primary" id="wiz-start" ${L.connected && L.source !== "demo" ? "" : "disabled"}>${icon("play", 16)}Начать</button>
             ${L.connected && L.source !== "demo" ? "" : `<span class="muted small"> Стелька не подключена</span>`}`
      }`;
    $("#wiz-start")?.addEventListener("click", () => {
      wizard = { side, pad: 0, acc: new Array(8).fill(0), started: performance.now(), result: [] };
      render();
    });
    $("#wiz-cancel")?.addEventListener("click", () => {
      wizard = null;
      render();
    });
    $("#wiz-skip")?.addEventListener("click", () => nextPad(-1));
  }

  function nextPad(ch: number) {
    if (!wizard) return;
    wizard.result.push(ch);
    wizard.pad++;
    wizard.acc = new Array(8).fill(0);
    wizard.started = performance.now();
    if (wizard.pad >= PADS.length) {
      const m = structuredClone(store.map);
      m[wizard.side] = wizard.result;
      store.setMap(m);
      toast(`Раскладка ${SIDE_NAME[wizard.side].toLowerCase()} стельки сохранена`, "ok");
      wizard = null;
    }
    render();
  }

  // мастер: копим |Δ| по каналам 3 секунды, берём самый активный незанятый
  let raf = 0;
  const tick = () => {
    raf = requestAnimationFrame(tick);
    if (!wizard) return;
    const L = live[wizard.side];
    const d = L.delta;
    for (let c = 0; c < d.length && c < 8; c++) wizard.acc[c] += Math.abs(d[c]);
    const el = root.querySelector<HTMLElement>("#wiz-prog");
    const p = (performance.now() - wizard.started) / 3000;
    if (el) el.style.width = `${Math.min(100, p * 100)}%`;
    if (p >= 1) {
      const used = new Set(wizard.result);
      let best = -1;
      let bv = 0;
      wizard.acc.forEach((v, c) => {
        if (!used.has(c) && v > bv) {
          bv = v;
          best = c;
        }
      });
      const sorted = [...wizard.acc].sort((a, b) => b - a);
      if (best < 0 || bv < sorted[Math.min(3, sorted.length - 1)] * 1.8) {
        toast("Не понял, какой канал откликнулся. Нажмите на датчик сильнее", "warn");
        wizard.acc = new Array(8).fill(0);
        wizard.started = performance.now();
        return;
      }
      toast(`${PADS[wizard.pad].label} → c${best + 1}`, "ok");
      nextPad(best);
    }
  };
  raf = requestAnimationFrame(tick);
  const off1 = store.on((w) => (w === "results" ? render() : undefined));
  const off2 = onLive(render);
  render();
  return () => {
    cancelAnimationFrame(raf);
    off1();
    off2();
  };
}
