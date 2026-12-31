# {{name}}

A command-line program.

- `nazm run .` runs it.
- `nazm check .` checks it without running it.
- `nazm test tests` replays the tests, interpreted and compiled.
- `nazm build . -o {{name}}` builds an executable.
- `nazm lock .` pins its packages, and `nazm doc . -o api` writes its documentation.
