import { icon } from "./icons";

export function toast(text: string, kind: "ok" | "warn" | "err" = "ok") {
  let box = document.getElementById("toasts");
  if (!box) {
    box = document.createElement("div");
    box.id = "toasts";
    document.body.appendChild(box);
  }
  const el = document.createElement("div");
  el.className = `toast ${kind}`;
  el.innerHTML = `${icon(kind === "ok" ? "check" : "alert", 16)}<span></span>`;
  el.querySelector("span")!.textContent = text;
  box.appendChild(el);
  setTimeout(() => el.classList.add("out"), kind === "err" ? 6000 : 3200);
  setTimeout(() => el.remove(), kind === "err" ? 6400 : 3600);
}
