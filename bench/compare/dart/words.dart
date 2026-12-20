import 'dart:io';

void main(List<String> args) {
  final counts = <String, int>{};
  for (final w in File(args[0]).readAsStringSync().split(RegExp(r'[ \n]+'))) {
    if (w.isEmpty) continue;
    counts[w] = (counts[w] ?? 0) + 1;
  }
  print(counts.length);
  final all = counts.entries.toList()
    ..sort((a, b) {
      if (a.value != b.value) return b.value.compareTo(a.value);
      return a.key.compareTo(b.key);
    });
  for (final e in all.take(10)) {
    print('${e.key} ${e.value}');
  }
}
