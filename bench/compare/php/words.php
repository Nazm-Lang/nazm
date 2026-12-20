<?php
$counts = [];
foreach (preg_split('/\s+/', file_get_contents($argv[1]), -1, PREG_SPLIT_NO_EMPTY) as $w) {
    $counts[$w] = ($counts[$w] ?? 0) + 1;
}
$words = array_map('strval', array_keys($counts));
usort($words, fn($a, $b) => $counts[$b] <=> $counts[$a] ?: strcmp($a, $b));
echo count($counts), "\n";
foreach (array_slice($words, 0, 10) as $w) {
    echo $w, " ", $counts[$w], "\n";
}
