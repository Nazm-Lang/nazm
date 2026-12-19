use strict;
use warnings;

open(my $fh, '<', $ARGV[0]) or die "open: $!";
my $text = do { local $/; <$fh> };
close($fh);

my %counts;
$counts{$_}++ for split ' ', $text;

my @words = sort { $counts{$b} <=> $counts{$a} or $a cmp $b } keys %counts;
print scalar(@words), "\n";
print "$_ $counts{$_}\n" for @words[0 .. 9];
