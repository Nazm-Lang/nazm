# Two refusals of a rename whose words differ from the frozen reference's on purpose (0.13.3): the reference has
# the blanks of a broken source line in the middle of its sentence, 14 and 18 of them. One blank here, and the
# length its frame states less by the ones taken out; nothing else of the reference's output is touched.
#
#   perl -0pi lsp-own-words.pl REFERENCE-OUTPUT
s/Content-Length: (\d+)(\r\n\r\n\{[^\r]*?"message":"this client does not accept versioned edits, so a rename could be applied to a) {14}(document that has since changed")/"Content-Length: " . ($1 - 13) . "$2 $3"/ge;
s/Content-Length: (\d+)(\r\n\r\n\{[^\r]*? must change and is not open; a closed file's content cannot be made a) {18}(condition of the edit, so open it and ask again")/"Content-Length: " . ($1 - 17) . "$2 $3"/ge;
# What this server does and the reference does not (0.14): three abilities more in the answer to `initialize`.
s/Content-Length: (\d+)(\r\n\r\n\{[^\r]*?"definitionProvider":true,)("documentSymbolProvider":true,"hoverProvider":true,)("positionEncoding")/"Content-Length: " . ($1 + 92) . "$2" . '"documentFormattingProvider":true,"documentHighlightProvider":true,' . "$3" . '"inlayHintProvider":true,' . $4/ge;
