// The extension in a real VS Code, with the \`nazm\` that NAZM names: VSCODE names an installed one, or one is fetched.
const path = require("path");
const fs = require("fs");
const os = require("os");
const { runTests } = require("@vscode/test-electron");

(async () => {
  if (!process.env.NAZM) { console.log("editor: skipped (NAZM names no nazm)"); return; }
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "nz-"));
  fs.mkdirSync(path.join(folder, "w/.vscode"), { recursive: true });
  fs.writeFileSync(path.join(folder, "w/p.nz"), "fn twice(n: Int) -> Int { n * 2 }\nfn main() -> Int {\n  let x =   twice(4)\n    x - 8\n}\n");
  fs.writeFileSync(path.join(folder, "w/.vscode/settings.json"), JSON.stringify({ "nazm.path": path.resolve(process.env.NAZM) }));
  await runTests({
    vscodeExecutablePath: process.env.VSCODE || undefined,
    extensionDevelopmentPath: path.join(__dirname, ".."),
    extensionTestsPath: path.join(__dirname, "session.js"),
    launchArgs: [path.join(folder, "w"), "--disable-extensions", "--disable-workspace-trust", "--user-data-dir", path.join(folder, "u")],
  });
})().catch((e) => { console.log("FAILED: " + e); process.exit(1); });
