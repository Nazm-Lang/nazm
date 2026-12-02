# Word frequencies

Write a {language} program in `{file}` (in the current directory) that does this:

Read all of standard input. A word is a maximal run of ASCII letters (A-Z, a-z); any other character separates words. Words are compared in lower case. Print each distinct word with its count, one per line, as the word, a single space, then the count. Order the lines by count, highest first, and words with equal counts by byte order of the word. If there are no words, print nothing.

Example. Given this standard input:

```
the cat and The dog
and THE end
```

the program prints:

```
the 3
and 2
cat 1
dog 1
end 1
```

The program is run as `{run}`, with input on standard input and output read from standard output. Work only in the current directory; the session already starts in it. The shell is limited: each command must start with `{tool}`, `printf` or `echo`, and they may be piped together (`printf 'x\n' | {run}`), but nothing else, including `cd`, `cat` and redirection into files, is allowed. Write and edit files with the file tools. When you are finished, stop. Your program will be judged on inputs you have not seen.
