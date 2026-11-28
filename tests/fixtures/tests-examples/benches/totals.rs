fn main() {
    let lines: Vec<u64> = (1..=1000).collect();
    println!("{}", orders::total(&lines));
}
