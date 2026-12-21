import "./styles.css";
import { icon } from "./ui/icons";
import { mountAnalysis } from "./views/analysis";
import { mountHelp } from "./views/help";
import { mountLive } from "./views/live";
import { mountSensors } from "./views/sensors";

type ViewId = "analysis" | "live" | "sensors" | "help";
const NAV: { id: ViewId; label: string; icon: string }[] = [
  { id: "analysis", label: "Анализ CSV", icon: "footprints" },
  { id: "live", label: "Стелька", icon: "usb" },
  { id: "sensors", label: "Датчики", icon: "cpu" },
  { id: "help", label: "Справка", icon: "help" },
];

const app = document.getElementById("app")!;
app.innerHTML = `
  <nav class="side">
    <div class="brand"><img src="/icon.png" alt=""/><div><b>Smart Insole</b><span>шаги · ПК</span></div></div>
    <div class="nav">${NAV.map((n) => `<button data-view="${n.id}">${icon(n.icon, 18)}<span>${n.label}</span></button>`).join("")}</div>
    <div class="side-foot">
      <button id="theme" title="Тема">${icon("moon", 18)}<span>Тёмная тема</span></button>
    </div>
  </nav>
  <main id="view"></main>`;

const view = document.getElementById("view")!;
let unmount: (() => void) | null = null;

function show(id: ViewId) {
  unmount?.();
  view.innerHTML = "";
  const host = document.createElement("div");
  host.className = "view-host";
  view.appendChild(host);
  app.querySelectorAll<HTMLElement>("[data-view]").forEach((b) => b.classList.toggle("on", b.dataset.view === id));
  unmount =
    id === "analysis" ? mountAnalysis(host) : id === "live" ? mountLive(host, () => show("analysis")) : id === "sensors" ? mountSensors(host) : mountHelp(host);
  localStorage.setItem("insole.view", id);
}

app.querySelectorAll<HTMLElement>("[data-view]").forEach((b) => b.addEventListener("click", () => show(b.dataset.view as ViewId)));

function applyTheme(dark: boolean) {
  document.documentElement.dataset.theme = dark ? "dark" : "light";
  const t = document.getElementById("theme")!;
  t.innerHTML = `${icon(dark ? "sun" : "moon", 18)}<span>${dark ? "Светлая тема" : "Тёмная тема"}</span>`;
  localStorage.setItem("insole.theme", dark ? "dark" : "light");
}
document.getElementById("theme")!.addEventListener("click", () => {
  applyTheme(document.documentElement.dataset.theme !== "dark");
  show((localStorage.getItem("insole.view") as ViewId) || "analysis");
});
applyTheme(localStorage.getItem("insole.theme") === "dark");
show((localStorage.getItem("insole.view") as ViewId) || "analysis");
