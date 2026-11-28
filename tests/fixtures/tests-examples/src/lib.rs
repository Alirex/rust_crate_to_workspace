/// Sum of the line totals in cents.
#[must_use]
pub fn total(lines: &[u64]) -> u64 {
    lines.iter().sum()
}
