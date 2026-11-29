import { readFileSync } from "node:fs";

const data: string = readFileSync(0, "utf8");
const table: [number, string][] = [
  [1000, "M"], [900, "CM"], [500, "D"], [400, "CD"], [100, "C"], [90, "XC"],
  [50, "L"], [40, "XL"], [10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"],
];
for (const w of data.split(/\s+/)) {
  if (w === "") continue;
  let n = Number(w);
  let out = "";
  for (const [value, sym] of table) {
    while (n >= value) {
      out += sym;
      n -= value;
    }
  }
  console.log(out);
}
