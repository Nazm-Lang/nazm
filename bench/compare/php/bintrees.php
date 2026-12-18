<?php
function make(int $depth): ?array
{
    return $depth > 0 ? [make($depth - 1), make($depth - 1)] : null;
}

function check(?array $tree): int
{
    return $tree === null ? 1 : 1 + check($tree[0]) + check($tree[1]);
}

$minDepth = 4;
$maxDepth = max(isset($argv[1]) ? (int)$argv[1] : 10, $minDepth + 2);
$stretch = $maxDepth + 1;
echo "stretch tree of depth $stretch\t check: ", check(make($stretch)), "\n";
$longLived = make($maxDepth);
for ($d = $minDepth; $d <= $maxDepth; $d += 2) {
    $iterations = 1 << ($maxDepth - $d + $minDepth);
    $total = 0;
    for ($i = 0; $i < $iterations; $i++) {
        $total += check(make($d));
    }
    echo "$iterations\t trees of depth $d\t check: $total\n";
}
echo "long lived tree of depth $maxDepth\t check: ", check($longLived), "\n";
