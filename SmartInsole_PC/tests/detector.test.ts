// Проверка детектора на примерах: результат должен совпадать с эталонной разметкой *_steps.csv
// (её сделал тот же алгоритм в мобильном приложении / Python). Запуск: npm test
import { readFileSync, readdirSync } from "node:fs";
import { compareWithLabels, parseRecordingCsv, parseStepsCsv } from "../src/core/csv.ts";
import { DEFAULT_PARAMS, detectSteps } from "../src/core/detector.ts";

const dir = new URL("../public/examples/", import.meta.url);
let failed = 0;
for (const f of readdirSync(dir).filter((n) => /_(left|right)\.csv$/.test(n))) {
  const rec = parseRecordingCsv(readFileSync(new URL(f, dir), "utf8"), f);
  const labels = parseStepsCsv(readFileSync(new URL(f.replace(".csv", "_steps.csv"), dir), "utf8"));
  const res = detectSteps(rec, DEFAULT_PARAMS);
  const c = compareWithLabels(res.steps, labels, 0.02);
  const ok = c.tp === labels.length && res.steps.length === labels.length;
  if (!ok) failed++;
  console.log(`${ok ? "OK  " : "FAIL"} ${f}: найдено ${res.steps.length}, по эталону ${labels.length}, совпало ${c.tp}`);
}
if (failed) process.exit(1);
