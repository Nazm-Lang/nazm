// The whole client: start `nazm lsp` and let the protocol do the rest. Every answer is the compiler's (`docs/internal/architecture.md`
// §7.76); nothing here knows the language.
const vscode = require("vscode");
const { LanguageClient } = require("vscode-languageclient/node");

const program = () => vscode.workspace.getConfiguration("nazm").get("path", "nazm");
let client;

async function start() {
  const server = { command: program(), args: ["lsp"] };
  client = new LanguageClient("nazm", "Nazm", { run: server, debug: server }, { documentSelector: [{ scheme: "file", language: "nazm" }] });
  // Without it, colouring and snippets go on.
  await client.start().catch(async (e) => {
    client = undefined;
    vscode.window.showErrorMessage(`Nazm: \`${server.command} lsp\` does not start (${(e && e.message) || e}). Install nazm, or say where it is.`, "How to install", "Settings").then((chosen) => {
      if (chosen === "How to install") vscode.env.openExternal(vscode.Uri.parse("https://nazm.dev"));
      if (chosen === "Settings") vscode.commands.executeCommand("workbench.action.openSettings", "nazm.path");
    });
  });
}
const stop = async () => client && client.stop();
const restart = () => stop().then(start);

async function run() {
  const { document } = vscode.window.activeTextEditor || {};
  if (!document || document.languageId !== "nazm" || document.uri.scheme !== "file") return;
  await document.save();
  // Its own process, not a line for a shell, which could read more in a file's name than a name.
  const ran = new vscode.ProcessExecution(program(), ["run", document.uri.fsPath]);
  await vscode.tasks.executeTask(new vscode.Task({ type: "nazm" }, vscode.TaskScope.Workspace, "run", "nazm", ran));
}

function activate(context) {
  const changed = vscode.workspace.onDidChangeConfiguration((e) => e.affectsConfiguration("nazm.path") && restart());
  context.subscriptions.push(vscode.commands.registerCommand("nazm.restart", restart), vscode.commands.registerCommand("nazm.run", run), changed);
  return start();
}
module.exports = { activate, deactivate: stop };
