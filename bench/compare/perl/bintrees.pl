use strict;
use warnings;

sub make {
    my ($depth) = @_;
    return $depth > 0 ? [make($depth - 1), make($depth - 1)] : [];
}

sub check {
    my ($t) = @_;
    return @$t ? 1 + check($t->[0]) + check($t->[1]) : 1;
}

my $min_depth = 4;
my $max_depth = $ARGV[0] // 10;
$max_depth = $min_depth + 2 if $max_depth < $min_depth + 2;
my $stretch = $max_depth + 1;
printf "stretch tree of depth %d\t check: %d\n", $stretch, check(make($stretch));
my $long_lived = make($max_depth);
for (my $d = $min_depth; $d <= $max_depth; $d += 2) {
    my $iterations = 1 << ($max_depth - $d + $min_depth);
    my $total = 0;
    $total += check(make($d)) for 1 .. $iterations;
    printf "%d\t trees of depth %d\t check: %d\n", $iterations, $d, $total;
}
printf "long lived tree of depth %d\t check: %d\n", $max_depth, check($long_lived);
