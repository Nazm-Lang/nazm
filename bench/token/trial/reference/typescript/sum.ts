import { readFileSync } from "node:fs";

const data: string = readFileSync(0, "utf8");
let total = 0n;
for (const w of data.split(/\s+/)) {
  if (w !== "") total += BigInt(w);
}
console.log(total.toString());
