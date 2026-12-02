import sys

data = sys.stdin.read()
print(sum(int(w) for w in data.split()))
