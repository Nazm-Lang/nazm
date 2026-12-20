counts = Hash(String, Int64).new(0_i64)
File.read(ARGV[0]).split do |w|
  counts[w] += 1
end
puts counts.size
counts.to_a.sort { |a, b| a[1] != b[1] ? b[1] <=> a[1] : a[0] <=> b[0] }.first(10).each do |w, n|
  puts "#{w} #{n}"
end
