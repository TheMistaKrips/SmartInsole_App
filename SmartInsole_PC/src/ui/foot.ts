import { PADS, PAD_R, padPos, solePath, SIDE_NAME, type Side } from "../core/layout";

export interface FootOptions {
  side: Side;
  /** Интенсивность каждого датчика Д1…Д7, 0..1. */
  heat?: number[];
  /** Подписи под датчиками (например «c3»). */
  sub?: (string | null)[];
  highlight?: number | null;
  showLabels?: boolean;
  title?: boolean;
  compact?: boolean;
}

const sideColor = (s: Side) => (s === "left" ? "var(--left)" : "var(--right)");

/** Стелька с датчиками (SVG). Датчики — кружки, заливка по интенсивности. */
export function footSvg(o: FootOptions): string {
  const { side } = o;
  const heat = o.heat ?? PADS.map(() => 0);
  const col = sideColor(side);
  const pads = PADS.map((p, i) => {
    const { x, y } = padPos(side, p);
    const h = Math.max(0, Math.min(1, heat[i] ?? 0));
    const hl = o.highlight === i;
    const glow = h > 0.02 ? `<circle cx="${x}" cy="${y}" r="${PAD_R + 9 * h}" fill="${col}" opacity="${0.18 * h}"/>` : "";
    const sub = o.sub?.[i];
    return `<g class="pad${hl ? " hl" : ""}" data-pad="${i}" data-side="${side}">
      ${glow}
      <circle class="pad-ring" cx="${x}" cy="${y}" r="${PAD_R}" />
      <circle cx="${x}" cy="${y}" r="${PAD_R - 1.6}" fill="${col}" opacity="${0.12 + 0.88 * h}"/>
      ${o.showLabels === false ? "" : `<text x="${x}" y="${y + 1.4}" class="pad-label${h > 0.55 ? " on" : ""}">${p.label}</text>`}
      ${sub ? `<text x="${x}" y="${y + PAD_R + 6}" class="pad-sub">${sub}</text>` : ""}
    </g>`;
  }).join("");
  const title = o.title === false ? "" : `<div class="foot-title"><span class="dot" style="background:${col}"></span>${SIDE_NAME[side]}</div>`;
  return `<div class="foot${o.compact ? " compact" : ""}">${title}
    <svg viewBox="-4 -2 108 256" preserveAspectRatio="xMidYMid meet">
      <path d="${solePath(side)}" class="sole"/>
      <text x="50" y="-0" class="zone-label" dy="0"></text>
      ${pads}
    </svg></div>`;
}
