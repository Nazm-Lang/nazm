import { readFileSync } from "node:fs";

const data: string = readFileSync(0, "utf8");
const lines = data.split("\n");
if (lines.length > 0 && lines[lines.length - 1] === "") lines.pop();
for (const line of lines) {
  let out = "";
  let i = 0;
  while (i < line.length) {
    let j = i;
    while (j < line.length && line[j] === line[i]) j++;
    out += line[i] + String(j - i);
    i = j;
  }
  console.log(out);
}
