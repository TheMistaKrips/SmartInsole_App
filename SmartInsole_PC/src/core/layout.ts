// Расположение 7 датчиков на стельке — по фотографии стельки команды:
// 3 в передней части (носок), 2 в середине стопы, 2 в пятке.
// Координаты для ПРАВОЙ стопы в системе 100×250, носок сверху; левая — зеркально.
// Каналы в CSV: c1…c8 (8 входов мультиплексора), c8 на записях почти не меняется — не подключён.

export type Side = "left" | "right";
export const SIDES: Side[] = ["left", "right"];
export const SIDE_NAME: Record<Side, string> = { left: "Левая", right: "Правая" };

export interface Pad {
  id: number;
  label: string;
  zone: string;
  x: number;
  y: number;
}

export const PADS: Pad[] = [
  { id: 0, label: "Д1", zone: "Носок, большой палец", x: 31, y: 35 },
  { id: 1, label: "Д2", zone: "Носок, внутренняя сторона", x: 38, y: 67 },
  { id: 2, label: "Д3", zone: "Носок, внешняя сторона", x: 70, y: 67 },
  { id: 3, label: "Д4", zone: "Середина, внутри", x: 45, y: 129 },
  { id: 4, label: "Д5", zone: "Середина, снаружи", x: 73, y: 129 },
  { id: 5, label: "Д6", zone: "Пятка, внутри", x: 42, y: 215 },
  { id: 6, label: "Д7", zone: "Пятка, снаружи", x: 67, y: 218 },
];

export const PAD_R = 8.5;

/** Контур стельки (правая), повторяет форму с фото: широкий носок, узкая пятка. */
export const SOLE_PATH =
  "M50 4 C74 4 92 22 92 56 C92 86 84 110 82 140 C80 170 83 196 80 220 C78 240 66 248 52 248 " +
  "C37 248 26 238 26 220 C26 196 30 176 27 152 C24 126 8 100 8 62 C8 26 26 4 50 4 Z";

export function padPos(side: Side, p: Pad): { x: number; y: number } {
  return side === "right" ? { x: p.x, y: p.y } : { x: 100 - p.x, y: p.y };
}

export function solePath(side: Side): string {
  if (side === "right") return SOLE_PATH;
  return SOLE_PATH.replace(/(-?\d+(?:\.\d+)?) (-?\d+(?:\.\d+)?)/g, (_, x, y) => `${100 - Number(x)} ${y}`);
}

/** Какой канал CSV (0-based) подключён к датчику Д1…Д7. -1 — нет. */
export type ChannelMap = Record<Side, number[]>;

export const DEFAULT_MAP: ChannelMap = {
  left: [0, 1, 2, 3, 4, 5, 6],
  right: [0, 1, 2, 3, 4, 5, 6],
};

const KEY = "insole.channelMap.v1";

export function loadMap(): ChannelMap {
  try {
    const j = JSON.parse(localStorage.getItem(KEY) ?? "");
    if (Array.isArray(j.left) && Array.isArray(j.right) && j.left.length === 7 && j.right.length === 7) return j;
  } catch {
    /* по умолчанию */
  }
  return structuredClone(DEFAULT_MAP);
}

export function saveMap(m: ChannelMap) {
  localStorage.setItem(KEY, JSON.stringify(m));
}
