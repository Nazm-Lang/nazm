// The whole client: start `nazm lsp` on standard input and output and let the protocol do the rest. Diagnostics, definition, references,
// hover, completion, signature help, rename, symbols, call hierarchy, quick fixes, inlay hints, laying out and semantic tokens are all the
// compiler's (`docs/internal/architecture.md` §7.76); nothing here knows the language.
const vscode = require("vscode");
const { LanguageClient } = require("vscode-languageclient/node");

const INSTALL = "https://nazm.dev";
let client;

function program() {
  return vscode.workspace.getConfiguration("nazm").get("path", "nazm");
}

async function start() {
  const command = program();
  const server = { command, args: ["lsp"] };
  const made = new LanguageClient("nazm", "Nazm", { run: server, debug: server }, { documentSelector: [{ scheme: "file", language: "nazm" }] });
  try {
    await made.start();
    client = made;
  } catch (e) {
    // Colouring and snippets go on without it.
    const shown = `Nazm: \`${command} lsp\` does not start (${e && e.message ? e.message : e}). Install nazm, or say where it is.`;
    vscode.window.showErrorMessage(shown, "How to install", "Settings").then((chosen) => {
      if (chosen === "How to install") vscode.env.openExternal(vscode.Uri.parse(INSTALL));
      if (chosen === "Settings") vscode.commands.executeCommand("workbench.action.openSettings", "nazm.path");
    });
  }
}

async function stop() {
  const had = client;
  client = undefined;
  if (had) await had.stop();
}

async function restart() {
  await stop();
  await start();
}

async function run() {
  const open = vscode.window.activeTextEditor;
  if (!open || open.document.languageId !== "nazm" || open.document.uri.scheme !== "file") return;
  await open.document.save();
  // As its own process and not a line for a shell, so that no file's name can be read as more than a name.
  const task = new vscode.Task({ type: "nazm", file: open.document.uri.fsPath }, vscode.TaskScope.Workspace, "run", "nazm", new vscode.ProcessExecution(program(), ["run", open.document.uri.fsPath]));
  await vscode.tasks.executeTask(task);
}

async function activate(context) {
  context.subscriptions.push(
    vscode.commands.registerCommand("nazm.restart", restart),
    vscode.commands.registerCommand("nazm.run", run),
    vscode.workspace.onDidChangeConfiguration((e) => e.affectsConfiguration("nazm.path") && restart()),
  );
  await start();
}

module.exports = { activate, deactivate: stop };
