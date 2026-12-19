local f = assert(io.open(arg[1], "rb"))
local text = f:read("*a")
f:close()

local counts, distinct = {}, 0
for w in text:gmatch("[^ \n]+") do
  local c = counts[w]
  if c then
    counts[w] = c + 1
  else
    counts[w] = 1
    distinct = distinct + 1
  end
end

local all = {}
for w, c in pairs(counts) do all[#all + 1] = { w, c } end
table.sort(all, function(a, b)
  if a[2] ~= b[2] then return a[2] > b[2] end
  return a[1] < b[1]
end)

print(distinct)
for i = 1, 10 do print(all[i][1] .. " " .. string.format("%d", all[i][2])) end
