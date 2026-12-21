import { DEFAULT_PARAMS, detectSteps, type DetectionResult, type DetectorParams, type Recording } from "./detector";
import { loadMap, saveMap, type ChannelMap, type Side } from "./layout";

export interface LoadedFile {
  rec: Recording;
  labels?: { tOn: number; tOff: number }[];
  labelsName?: string;
}

type Listener = (what: string) => void;

const PKEY = "insole.params.v1";

function loadParams(): DetectorParams {
  try {
    const j = JSON.parse(localStorage.getItem(PKEY) ?? "");
    return { ...DEFAULT_PARAMS, ...j, channels: Array.isArray(j.channels) ? j.channels : DEFAULT_PARAMS.channels.slice() };
  } catch {
    return structuredClone(DEFAULT_PARAMS);
  }
}

class Store {
  params: DetectorParams = loadParams();
  map: ChannelMap = loadMap();
  files: Partial<Record<Side, LoadedFile>> = {};
  results: Partial<Record<Side, DetectionResult>> = {};
  private listeners: Listener[] = [];
  private timer = 0;

  on(fn: Listener) {
    this.listeners.push(fn);
    return () => (this.listeners = this.listeners.filter((l) => l !== fn));
  }
  emit(what: string) {
    for (const l of this.listeners) l(what);
  }

  setParams(p: Partial<DetectorParams>, immediate = false) {
    this.params = { ...this.params, ...p };
    localStorage.setItem(PKEY, JSON.stringify(this.params));
    this.emit("params");
    // пересчёт с небольшой задержкой, чтобы ползунок не тормозил
    clearTimeout(this.timer);
    this.timer = window.setTimeout(() => this.recompute(), immediate ? 0 : 60);
  }

  setMap(m: ChannelMap) {
    this.map = m;
    saveMap(m);
    this.emit("map");
  }

  setFile(side: Side, f: LoadedFile | undefined) {
    if (f) this.files[side] = f;
    else {
      delete this.files[side];
      delete this.results[side];
    }
    this.recompute();
  }

  setLabels(side: Side, labels: { tOn: number; tOff: number }[], name: string) {
    const f = this.files[side];
    if (!f) return;
    f.labels = labels;
    f.labelsName = name;
    this.emit("results");
  }

  recompute() {
    for (const s of ["left", "right"] as Side[]) {
      const f = this.files[s];
      if (f) this.results[s] = detectSteps(f.rec, this.params);
    }
    this.emit("results");
  }
}

export const store = new Store();
