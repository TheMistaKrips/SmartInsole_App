import { parseRecordingCsv, recordingToCsv } from "../core/csv";
import {
  bindDeviceEvents, connectBle, connectUsb, demo, disconnect, isTauri, listPorts, live, onLive, saveTextFile, scanBle,
  type BleDevice, type PortInfo,
} from "../core/device";
import { SIDE_NAME, SIDES, type Side } from "../core/layout";
import { store } from "../core/store";
import { ChartGroup, SignalChart } from "../ui/chart";
import { footSvg } from "../ui/foot";
import { icon } from "../ui/icons";
import { toast } from "../ui/toast";
import { esc } from "./analysis";

type Mode = "usb" | "ble";
const ui: Record<Side, { mode: Mode; ports: PortInfo[]; port: string; baud: number; ble: BleDevice[]; bleId: string; busy: boolean }> = {
  left: { mode: "usb", ports: [], port: "", baud: 115200, ble: [], bleId: "", busy: false },
  right: { mode: "usb", ports: [], port: "", baud: 115200, ble: [], bleId: "", busy: false },
};
let recStart = 0;
const logOpen: Record<Side, boolean> = { left: false, right: false };

export function mountLive(root: HTMLElement, goAnalysis: () => void) {
  bindDeviceEvents();
  root.innerHTML = `
  <div class="page live">
    <header class="page-head">
      <div>
        <h1>Стелька вживую</h1>
        <p class="muted">Подключите стельки кабелем USB — так нет задержки Bluetooth. Bluetooth остаётся запасным вариантом.</p>
      </div>
      <div class="head-actions" id="live-actions"></div>
    </header>
    ${isTauri ? "" : `<div class="notice warn">${icon("alert", 18)}<div>Это окно браузера: подключение к стелькам работает только в приложении (<code>npm run tauri dev</code>). Демо-режим доступен.</div></div>`}
    <div class="conn-row" id="conns"></div>
    <div class="live-grid">
      <div class="card live-count" id="live-count"></div>
      <div class="card"><div class="card-head"><h3>${icon("footprints", 18)}Нагрузка сейчас</h3></div><div class="feet" id="live-feet"></div></div>
    </div>
    <div class="card charts">
      <div class="card-head"><h3>${icon("activity", 18)}Последние 8 секунд</h3><span class="muted small">огибающая, порог и шаги, как в анализе</span></div>
      <div id="live-charts"></div>
    </div>
  </div>`;
  const $ = <T extends HTMLElement>(s: string) => root.querySelector(s) as T;
  const group = new ChartGroup();
  const charts: Record<Side, SignalChart> = {} as Record<Side, SignalChart>;
  $("#live-charts").innerHTML = SIDES.map((s) => `<div class="chart-wrap" data-side="${s}"><div class="chart-label"><span class="dot ${s}"></span>${SIDE_NAME[s]}</div><div class="chart-host small"></div></div>`).join("");
  for (const s of SIDES) charts[s] = new SignalChart(root.querySelector(`.chart-wrap[data-side="${s}"] .chart-host`)!, group, false);

  function renderConn(side: Side) {
    const L = live[side];
    const u = ui[side];
    const el = root.querySelector<HTMLElement>(`.conn[data-side="${side}"]`)!;
    const src = L.source === "usb" ? "USB" : L.source === "ble" ? "Bluetooth" : L.source === "demo" ? "Демо" : "";
    const state = L.connected ? "on" : "off";
    el.innerHTML = `
      <div class="conn-head">
        <div class="up-icon ${side} ${L.connected ? "filled" : ""}">${icon(L.source === "ble" ? "bluetooth" : L.source === "demo" ? "play" : "usb", 20)}</div>
        <div class="grow"><b>${SIDE_NAME[side]} стелька</b><div class="status ${state}"><i></i>${L.connected ? `${src} · ${esc(L.status)}` : "Не подключена"}</div></div>
        ${L.connected ? `<button class="btn ghost" data-act="disc">${icon("unplug", 16)}Отключить</button>` : ""}
      </div>
      ${
        L.connected
          ? `<div class="conn-stats">
              <div><span class="m-label">Поток</span><b>${L.fps.toFixed(0)}</b><small> кадр/с</small></div>
              <div><span class="m-label">Задержка</span><b>${L.source === "demo" ? "—" : L.latency.toFixed(0)}</b><small> мс</small></div>
              <div><span class="m-label">Каналов</span><b>${L.nCh}</b><small>&nbsp;</small></div>
              <button class="btn ghost" data-act="zero" title="Встаньте спокойно и нажмите">${icon("target", 16)}Обнулить датчики</button>
            </div>`
          : `<div class="seg full">
              <button class="${u.mode === "usb" ? "on" : ""}" data-mode="usb">${icon("usb", 15)}USB-кабель</button>
              <button class="${u.mode === "ble" ? "on" : ""}" data-mode="ble">${icon("bluetooth", 15)}Bluetooth</button>
            </div>
            ${
              u.mode === "usb"
                ? `<div class="form-row">
                    <select data-f="port">${u.ports.length ? u.ports.map((p) => `<option value="${esc(p.name)}" ${p.name === u.port ? "selected" : ""}>${esc(p.name)}${p.description ? " — " + esc(p.description) : ""}${p.likely_insole ? " ★" : ""}</option>`).join("") : `<option value="">Нажмите «Обновить»</option>`}</select>
                    <button class="btn icon ghost" data-act="ports" title="Обновить список портов">${icon("refresh", 16)}</button>
                  </div>
                  <div class="form-row">
                    <select data-f="baud">${[115200, 230400, 460800, 921600, 2000000].map((b) => `<option ${b === u.baud ? "selected" : ""}>${b}</option>`).join("")}</select>
                    <button class="btn primary grow" data-act="usb" ${u.busy ? "disabled" : ""}>${icon("plug", 16)}Подключить</button>
                  </div>`
                : `<div class="form-row">
                    <select data-f="ble">${u.ble.length ? u.ble.map((d) => `<option value="${esc(d.id)}" ${d.id === u.bleId ? "selected" : ""}>${esc(d.name)} · ${d.rssi} дБм${d.likely_insole ? " ★" : ""}</option>`).join("") : `<option value="">Сначала найдите стельку</option>`}</select>
                    <button class="btn icon ghost" data-act="scan" title="Искать 4 секунды" ${u.busy ? "disabled" : ""}>${icon("search", 16)}</button>
                  </div>
                  <button class="btn primary full" data-act="ble" ${u.busy || !u.bleId ? "disabled" : ""}>${icon("bluetooth", 16)}Подключить</button>`
            }
            <button class="btn ghost full" data-act="demo">${icon("play", 16)}Демо без стельки</button>`
      }
      ${L.log.length ? `<details class="log" ${logOpen[side] ? "open" : ""}><summary>${icon("terminal", 14)}Журнал</summary><pre>${esc(L.log.slice(-30).join("\n"))}</pre></details>` : ""}`;
    el.querySelector("details")?.addEventListener("toggle", (e) => (logOpen[side] = (e.target as HTMLDetailsElement).open));
    el.querySelectorAll<HTMLElement>("[data-mode]").forEach((b) =>
      b.addEventListener("click", () => {
        u.mode = b.dataset.mode as Mode;
        renderConn(side);
        if (u.mode === "usb" && !u.ports.length) refreshPorts(side);
      }),
    );
    el.querySelector<HTMLSelectElement>("[data-f=port]")?.addEventListener("change", (e) => (u.port = (e.target as HTMLSelectElement).value));
    el.querySelector<HTMLSelectElement>("[data-f=baud]")?.addEventListener("change", (e) => (u.baud = Number((e.target as HTMLSelectElement).value)));
    el.querySelector<HTMLSelectElement>("[data-f=ble]")?.addEventListener("change", (e) => {
      u.bleId = (e.target as HTMLSelectElement).value;
      renderConn(side);
    });
    el.querySelectorAll<HTMLElement>("[data-act]").forEach((b) =>
      b.addEventListener("click", () => act(side, b.dataset.act!)),
    );
  }

  async function refreshPorts(side: Side) {
    try {
      const ports = await listPorts();
      for (const s of SIDES) {
        ui[s].ports = ports;
        if (!ports.some((p) => p.name === ui[s].port)) ui[s].port = "";
      }
      // предложить разные порты для левой и правой
      const likely = ports.filter((p) => p.likely_insole).map((p) => p.name);
      const pool = likely.length ? likely : ports.map((p) => p.name);
      if (!ui.left.port) ui.left.port = pool[0] ?? "";
      if (!ui.right.port) ui.right.port = pool.find((p) => p !== ui.left.port) ?? pool[0] ?? "";
      if (!ports.length) toast("Порты не найдены. Проверьте кабель: нужен кабель с передачей данных", "warn");
    } catch (e) {
      if (side) toast((e as Error).message ?? String(e), "warn");
    }
    SIDES.forEach(renderConn);
  }

  async function act(side: Side, a: string) {
    const u = ui[side];
    try {
      if (a === "ports") await refreshPorts(side);
      else if (a === "usb") {
        if (!u.port) return toast("Выберите порт стельки", "warn");
        const other = SIDES.find((s) => s !== side)!;
        if (live[other].source === "usb" && ui[other].port === u.port) return toast("Этот порт уже занят другой стелькой", "warn");
        u.busy = true;
        renderConn(side);
        await connectUsb(side, u.port, u.baud);
      } else if (a === "scan") {
        u.busy = true;
        renderConn(side);
        toast("Ищу стельки по Bluetooth…", "ok");
        u.ble = await scanBle();
        u.bleId = u.ble.find((d) => d.likely_insole)?.id ?? u.ble[0]?.id ?? "";
        if (!u.ble.length) toast("Ничего не найдено. Стелька включена и не подключена к телефону?", "warn");
      } else if (a === "ble") {
        u.busy = true;
        renderConn(side);
        const rep = await connectBle(side, u.bleId);
        if (rep && rep !== side) toast(`Внимание: стелька сообщает, что она ${rep === "left" ? "левая" : "правая"}`, "warn");
      } else if (a === "disc") await disconnect(side);
      else if (a === "zero") {
        live[side].zero();
        toast(`${SIDE_NAME[side]}: датчики обнулены`, "ok");
      } else if (a === "demo") {
        const r = await fetch(`/examples/measurement_13_10_13_18_07_${side}.csv`).then((x) => x.text());
        demo.start(side, parseRecordingCsv(r, "demo"));
      }
    } catch (e) {
      toast(typeof e === "string" ? e : (e as Error).message ?? String(e), "err");
    } finally {
      u.busy = false;
      renderConn(side);
    }
  }

  function renderActions() {
    const any = SIDES.some((s) => live[s].connected);
    const rec = SIDES.some((s) => live[s].recording);
    $("#live-actions").innerHTML = `
      <button class="btn ghost" id="btn-resetcnt" ${any ? "" : "disabled"}>${icon("reset", 16)}Сбросить счёт</button>
      ${
        rec
          ? `<button class="btn danger" id="btn-rec">${icon("stop", 16)}Остановить запись <span id="rec-time">0 с</span></button>`
          : `<button class="btn primary" id="btn-rec" ${any ? "" : "disabled"}>${icon("record", 16)}Записать CSV</button>`
      }`;
    $("#btn-resetcnt").addEventListener("click", () => {
      for (const s of SIDES) if (live[s].connected) live[s].reset(live[s].source === "demo" ? demo.fs : 200);
    });
    $("#btn-rec").addEventListener("click", async () => {
      if (!rec) {
        for (const s of SIDES) if (live[s].connected) live[s].recording = [];
        recStart = performance.now();
        renderActions();
        return;
      }
      const stamp = new Date();
      const name = `measurement_${pad(stamp.getDate())}_${pad(stamp.getMonth() + 1)}_${pad(stamp.getHours())}_${pad(stamp.getMinutes())}_${pad(stamp.getSeconds())}`;
      for (const s of SIDES) {
        const rows = live[s].recording;
        live[s].recording = null;
        if (!rows || rows.length < 20) continue;
        const csv = recordingToCsv(rows.map((r) => r[0] / 1e6), rows.map((r) => r.slice(1)));
        const path = await saveTextFile(`${name}_${s}.csv`, csv).catch((e) => {
          toast(String(e), "err");
          return null;
        });
        store.setFile(s, { rec: parseRecordingCsv(csv, `${name}_${s}.csv`) });
        if (path) toast(`Сохранено: ${path}`, "ok");
      }
      renderActions();
      toast("Запись открыта на экране «Анализ»", "ok");
      goAnalysis();
    });
  }

  $("#conns").innerHTML = SIDES.map((s) => `<div class="card conn" data-side="${s}"></div>`).join("");
  SIDES.forEach(renderConn);
  renderActions();
  if (isTauri && !ui.left.ports.length) refreshPorts("left");

  // перерисовка 30 раз в секунду
  let raf = 0;
  let lastConn = 0;
  const tick = () => {
    raf = requestAnimationFrame(tick);
    const now = performance.now();
    let tEnd = 0;
    for (const s of SIDES) {
      const L = live[s];
      if (L.t.length) tEnd = Math.max(tEnd, L.t[L.t.length - 1]);
      charts[s].data = { time: L.t, env: L.env, thr: L.thr, steps: L.stepTimes, color: getComputedStyle(document.documentElement).getPropertyValue(s === "left" ? "--left" : "--right").trim() };
    }
    group.full = { t0: Math.max(0, tEnd - 8), t1: Math.max(8, tEnd) };
    group.view = { ...group.full };
    group.redraw();
    const total = live.left.steps + live.right.steps;
    const strides = SIDES.map((s) => live[s].stride).filter((x) => x > 0);
    const cad = strides.length ? (2 * 60) / (strides.reduce((a, b) => a + b, 0) / strides.length) : 0;
    $("#live-count").innerHTML = `
      <span class="m-label">${icon("footprints", 15)}Шагов</span>
      <span class="big-num">${total}</span>
      <div class="split">${SIDES.map((s) => `<span class="pill ${s}"><i></i>${SIDE_NAME[s]}: <b>${live[s].steps}</b></span>`).join("")}</div>
      <div class="metrics compact">
        <div class="metric"><span class="m-label">${icon("gauge", 15)}Каденс</span><span class="m-val">${cad ? Math.round(cad) : "—"}<small> шаг/мин</small></span></div>
        <div class="metric"><span class="m-label">${icon("zap", 15)}Задержка</span><span class="m-val">${SIDES.filter((s) => live[s].connected && live[s].source !== "demo").map((s) => live[s].latency.toFixed(0)).join(" / ") || "—"}<small> мс</small></span></div>
      </div>`;
    $("#live-feet").innerHTML = SIDES.map((s) => footSvg({ side: s, heat: live[s].connected ? live[s].heat : undefined })).join("");
    const rt = root.querySelector("#rec-time");
    if (rt) rt.textContent = `${Math.round((now - recStart) / 1000)} с`;
    if (now - lastConn > 1000) {
      lastConn = now;
      for (const s of SIDES) if (live[s].connected) renderConn(s);
    }
  };
  raf = requestAnimationFrame(tick);
  const offLive = onLive(() => {
    SIDES.forEach(renderConn);
    renderActions();
  });
  return () => {
    cancelAnimationFrame(raf);
    offLive();
    for (const s of SIDES) charts[s].destroy();
  };
}

const pad = (n: number) => String(n).padStart(2, "0");
