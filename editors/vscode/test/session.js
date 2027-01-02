// Run inside VS Code: what a person sees in a Nazm file, each answer through the editor's own commands.
const assert = require("assert");
const path = require("path");
const vscode = require("vscode");

async function until(what, ask) {
  for (let i = 0; i < 100; i++) {
    const got = await ask();
    if (got) return got;
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error("never: " + what);
}

exports.run = async () => {
  const uri = vscode.Uri.file(path.join(vscode.workspace.workspaceFolders[0].uri.fsPath, "p.nz"));
  const doc = await vscode.workspace.openTextDocument(uri);
  await vscode.window.showTextDocument(doc);
  assert.strictEqual(doc.languageId, "nazm");
  const whole = new vscode.Range(0, 0, doc.lineCount, 0);
  const label = (h) => (typeof h.label === "string" ? h.label : h.label.map((p) => p.value).join(""));
  const hints = await until("hints", async () => { const h = await vscode.commands.executeCommand("vscode.executeInlayHintProvider", uri, whole); return h && h.length ? h : undefined; });
  assert.deepStrictEqual(hints.map(label), [": Int", "n:"]);
  const edits = await vscode.commands.executeCommand("vscode.executeFormatDocumentProvider", uri, { tabSize: 4, insertSpaces: true });
  const made = new vscode.WorkspaceEdit();
  made.set(uri, edits);
  await vscode.workspace.applyEdit(made);
  assert.ok(doc.getText().includes("\n    let x = twice(4)\n"), doc.getText());
  const wrong = new vscode.WorkspaceEdit();
  wrong.replace(uri, new vscode.Range(0, 26, 0, 31), "true");
  await vscode.workspace.applyEdit(wrong);
  const said = await until("a diagnostic", () => { const d = vscode.languages.getDiagnostics(uri); return d.length ? d : undefined; });
  assert.ok(/^N0\d\d\d$/.test(String(said[0].code.value || said[0].code)), JSON.stringify(said[0]));
  await vscode.commands.executeCommand("nazm.restart");
  await until("hints after a restart", async () => { const h = await vscode.commands.executeCommand("vscode.executeInlayHintProvider", uri, whole); return h && h.length; });
  // No `nazm` where the setting says: said, with what to do, and the editor goes on.
  const told = [];
  const show = vscode.window.showErrorMessage;
  vscode.window.showErrorMessage = (m, ...rest) => { told.push([m, ...rest]); return Promise.resolve(undefined); };
  try {
    await vscode.workspace.getConfiguration("nazm").update("path", "/no/such/nazm", vscode.ConfigurationTarget.Workspace);
    await until("word of a missing nazm", () => told.some((t) => t[0].includes("/no/such/nazm") && t.includes("How to install")));
  } finally {
    vscode.window.showErrorMessage = show;
  }
  console.log("editor: every check passed");
};
