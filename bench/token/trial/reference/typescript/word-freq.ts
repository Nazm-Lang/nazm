import { readFileSync } from "node:fs";

const data: string = readFileSync(0, "utf8");
const counts = new Map<string, number>();
for (const m of data.matchAll(/[A-Za-z]+/g)) {
  const w = m[0].toLowerCase();
  counts.set(w, (counts.get(w) ?? 0) + 1);
}
const rows = [...counts.entries()].sort((a, b) =>
  b[1] !== a[1] ? b[1] - a[1] : a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0,
);
for (const [w, n] of rows) console.log(`${w} ${n}`);
