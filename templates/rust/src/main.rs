fn greet(who: &str) -> String {
    format!("Hello, {who}!")
}

fn main() {
    println!("{}", greet("Rust"));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_greet() {
        assert_eq!(greet("Rust"), "Hello, Rust!");
    }
}
