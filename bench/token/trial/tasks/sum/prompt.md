# Sum of integers

Write a {language} program in `{file}` (in the current directory) that does this:

Read all of standard input. It holds whitespace-separated integers (each may be negative), spread over any number of lines. Print their sum as one line. If there are no integers, print 0. Every number and the sum fit in a signed 64-bit integer.

Example. Given this standard input:

```
3 4
-2
10
```

the program prints:

```
15
```

The program is run as `{run}`, with input on standard input and output read from standard output. Work only in the current directory; the session already starts in it. The shell is limited: each command must start with `{tool}`, `printf` or `echo`, and they may be piped together (`printf 'x\n' | {run}`), but nothing else, including `cd`, `cat` and redirection into files, is allowed. Write and edit files with the file tools. When you are finished, stop. Your program will be judged on inputs you have not seen.
