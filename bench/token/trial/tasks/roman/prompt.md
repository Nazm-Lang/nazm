# Roman numerals

Write a {language} program in `{file}` (in the current directory) that does this:

Read standard input as lines, each holding one integer from 1 to 3999. For each line print the number in Roman numerals, using the standard subtractive forms (4 is IV, 9 is IX, 40 is XL, 90 is XC, 400 is CD, 900 is CM). Print one output line per input line, in order.

Example. Given this standard input:

```
4
14
1994
```

the program prints:

```
IV
XIV
MCMXCIV
```

The program is run as `{run}`, with input on standard input and output read from standard output. Work only in the current directory; the session already starts in it. The shell is limited: each command must start with `{tool}`, `printf` or `echo`, and they may be piped together (`printf 'x\n' | {run}`), but nothing else, including `cd`, `cat` and redirection into files, is allowed. Write and edit files with the file tools. When you are finished, stop. Your program will be judged on inputs you have not seen.
