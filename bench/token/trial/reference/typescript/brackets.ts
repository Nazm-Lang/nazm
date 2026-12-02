import { readFileSync } from "node:fs";

const data: string = readFileSync(0, "utf8");
const lines = data.split("\n");
if (lines.length > 0 && lines[lines.length - 1] === "") lines.pop();
const pairs: Record<string, string> = { ")": "(", "]": "[", "}": "{" };
for (const line of lines) {
  const stack: string[] = [];
  let ok = true;
  for (const ch of line) {
    if ("([{".includes(ch)) {
      stack.push(ch);
    } else if (ch in pairs) {
      if (stack.pop() !== pairs[ch]) {
        ok = false;
        break;
      }
    }
  }
  console.log(ok && stack.length === 0 ? "yes" : "no");
}
