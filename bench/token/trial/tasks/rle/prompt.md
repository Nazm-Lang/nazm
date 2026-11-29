# Run-length encoding

Write a {language} program in `{file}` (in the current directory) that does this:

Read standard input as lines of ASCII text. For each line print its run-length encoding: each maximal run of one repeated character becomes that character followed by the length of the run in decimal. An empty line prints an empty line. Print one output line per input line, in order; a final newline does not start another line.

Example. Given this standard input:

```
aaabcc
z

```

the program prints:

```
a3b1c2
z1

```

The program is run as `{run}`, with input on standard input and output read from standard output. Work only in the current directory; the session already starts in it. The shell is limited: each command must start with `{tool}`, `printf` or `echo`, and they may be piped together (`printf 'x\n' | {run}`), but nothing else, including `cd`, `cat` and redirection into files, is allowed. Write and edit files with the file tools. When you are finished, stop. Your program will be judged on inputs you have not seen.
