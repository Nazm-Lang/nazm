local function make(depth)
  if depth > 0 then return { make(depth - 1), make(depth - 1) } end
  return {}
end

local function check(t)
  if t[1] then return 1 + check(t[1]) + check(t[2]) end
  return 1
end

local min_depth = 4
local max_depth = math.max(tonumber(arg[1] or 10), min_depth + 2)
local stretch = max_depth + 1
print(string.format("stretch tree of depth %d\t check: %d", stretch, check(make(stretch))))
local long_lived = make(max_depth)
for d = min_depth, max_depth, 2 do
  local iterations = 2 ^ (max_depth - d + min_depth)
  local total = 0
  for _ = 1, iterations do total = total + check(make(d)) end
  print(string.format("%d\t trees of depth %d\t check: %d", iterations, d, total))
end
print(string.format("long lived tree of depth %d\t check: %d", max_depth, check(long_lived)))
