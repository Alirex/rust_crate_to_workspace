#[test]
fn sums_lines() {
    assert_eq!(orders::total(&[100, 250]), 350);
}
