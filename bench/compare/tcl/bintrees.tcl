# a tree is a two-element list {left right}; a leaf is the empty list
proc make {depth} {
    if {$depth > 0} {
        incr depth -1
        return [list [make $depth] [make $depth]]
    }
    return {}
}

proc check {t} {
    if {[llength $t] == 0} { return 1 }
    expr {1 + [check [lindex $t 0]] + [check [lindex $t 1]]}
}

set min_depth 4
set max_depth [expr {$argc > 0 ? [lindex $argv 0] : 10}]
if {$max_depth < $min_depth + 2} { set max_depth [expr {$min_depth + 2}] }
set stretch [expr {$max_depth + 1}]
puts "stretch tree of depth $stretch\t check: [check [make $stretch]]"
set long_lived [make $max_depth]
for {set d $min_depth} {$d <= $max_depth} {incr d 2} {
    set iterations [expr {1 << ($max_depth - $d + $min_depth)}]
    set total 0
    for {set i 0} {$i < $iterations} {incr i} { incr total [check [make $d]] }
    puts "$iterations\t trees of depth $d\t check: $total"
}
puts "long lived tree of depth $max_depth\t check: [check $long_lived]"
