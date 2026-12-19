set f [open [lindex $argv 0] rb]
set text [read $f]
close $f

set counts [dict create]
foreach w [split $text " \n"] {
    if {$w eq ""} continue
    dict incr counts $w
}

set all {}
dict for {w c} $counts { lappend all [list $w $c] }
set all [lsort -command {apply {{a b} {
    set d [expr {[lindex $b 1] - [lindex $a 1]}]
    if {$d != 0} { return $d }
    string compare [lindex $a 0] [lindex $b 0]
}}} $all]

puts [dict size $counts]
foreach p [lrange $all 0 9] { puts "[lindex $p 0] [lindex $p 1]" }
