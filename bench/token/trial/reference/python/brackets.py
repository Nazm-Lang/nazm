import sys

data = sys.stdin.read()
lines = data.split("\n")
if lines and lines[-1] == "":
    lines.pop()
pairs = {")": "(", "]": "[", "}": "{"}
for line in lines:
    stack = []
    ok = True
    for ch in line:
        if ch in "([{":
            stack.append(ch)
        elif ch in pairs:
            if not stack or stack.pop() != pairs[ch]:
                ok = False
                break
    print("yes" if ok and not stack else "no")
