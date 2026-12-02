import sys

data = sys.stdin.read()
lines = data.split("\n")
if lines and lines[-1] == "":
    lines.pop()
for line in lines:
    out = []
    i = 0
    while i < len(line):
        j = i
        while j < len(line) and line[j] == line[i]:
            j += 1
        out.append(line[i] + str(j - i))
        i = j
    print("".join(out))
