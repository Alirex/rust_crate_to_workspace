/// Price in cents after a discount in percent.
#[must_use]
pub fn discounted(cents: u64, percent: u64) -> u64 {
    cents * (100 - percent.min(100)) / 100
}
