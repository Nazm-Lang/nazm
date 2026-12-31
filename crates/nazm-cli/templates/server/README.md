# {{name}}

A worker pool over channels: it serves the requests in a file, one on each line, so it needs no
network to try.

- `nazm run . -- requests.txt` serves the example requests.
- `nazm test tests` checks the request handler.
- `nazm build . -o {{name}}` builds an executable.

`@std/net` has the sockets a server on a network needs.
