//! The name in scope nearest to one that is not defined: what a beginner's slip of the keys
//! meant (F7 of the beginner desk study). Diagnostic text only.

use super::Scopes;

impl Scopes {
    /// The name in scope nearest to `name`, when one is close enough to be a slip of the
    /// keys (F7). Distance is the number of single-byte insertions, deletions and
    /// substitutions between the two; at most two, and at most half the written name's
    /// length, so a one-letter name matches nothing. The nearest wins, and among equals the
    /// smaller name by bytes, so the answer does not depend on the order names are visited.
    /// Only plain identifiers are candidates.
    pub(super) fn nearest(&self, name: &str) -> Option<String> {
        let max = name.len().div_euclid(2).min(2);
        let mut best: Option<(usize, &str)> = None;
        for candidate in self.frames.iter().flat_map(|f| f.keys()) {
            let c = candidate.as_str();
            let plain = c
                .bytes()
                .next()
                .is_some_and(|b| b.is_ascii_alphabetic() || b == b'_')
                && c.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_');
            if !plain || c == name || c.len().abs_diff(name.len()) > max {
                continue;
            }
            let d = edit_distance(name.as_bytes(), c.as_bytes());
            if d <= max && best.is_none_or(|(bd, bn)| (d, c) < (bd, bn)) {
                best = Some((d, c));
            }
        }
        best.map(|(_, n)| n.to_owned())
    }
}

/// The fewest single-byte insertions, deletions and substitutions that turn `a` into `b`.
fn edit_distance(a: &[u8], b: &[u8]) -> usize {
    let mut prev: Vec<usize> = (0..=b.len()).collect();
    for (i, &x) in a.iter().enumerate() {
        let mut cur = Vec::with_capacity(b.len() + 1);
        let mut left = i + 1;
        cur.push(left);
        for (&y, pair) in b.iter().zip(prev.windows(2)) {
            let &[diagonal, above] = pair else { continue };
            left = (diagonal + usize::from(x != y))
                .min(above + 1)
                .min(left + 1);
            cur.push(left);
        }
        prev = cur;
    }
    prev.last().copied().unwrap_or(0)
}
