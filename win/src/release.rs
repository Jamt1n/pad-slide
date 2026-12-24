//! Which release is the newest, as GitHub tells it. ../mac/Release.swift follows the same rules.

/// 0.10 is newer than 0.9, and 0.5.0 is the same as 0.5. What is not a version is never newer.
pub fn newer(a: &str, b: &str) -> bool { numbers(a).zip(numbers(b)).is_some_and(|(a, b)| a > b) }

fn numbers(s: &str) -> Option<Vec<u32>> {
    let mut n = s.split('.').map(|p| p.bytes().all(|c| c.is_ascii_digit()).then(|| p.parse().ok())?).collect::<Option<Vec<u32>>>()?;
    while n.last() == Some(&0) { n.pop(); }
    Some(n)
}

/// GitHub forwards the address of the latest release to one that ends in /tag/v0.6. None for any other address.
pub fn latest(forwarded: &str) -> Option<&str> { forwarded.rsplit_once("/tag/v").map(|x| x.1).filter(|v| numbers(v).is_some()) }

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn versions_compare_by_number() {
        for (a, b, want) in [("0.6", "0.5", true), ("0.10", "0.9", true), ("1.0", "0.9.9", true), ("0.5.1", "0.5", true), ("0.5", "0.5", false), ("0.5.0", "0.5", false), ("0.5", "0.5.0", false),
            ("0.4", "0.5", false), ("", "0.5", false), ("0.6-beta", "0.5", false), ("0..6", "0.5", false), ("+1", "0.5", false), ("٦", "0.5", false), ("99999999999", "0.5", false)] {
            assert_eq!(newer(a, b), want, "{a} newer than {b}");
        }
    }

    #[test]
    fn the_version_is_in_the_address() {
        let named = |s: &str| latest(&format!("https://github.com/a/b/releases{s}")).map(String::from);
        assert_eq!([named("/tag/v0.6"), named("/tag/v0.10.1")], [Some("0.6".into()), Some("0.10.1".into())]);
        for s in ["", "/latest", "/tag/latest", "/tag/v", "/tag/v0.6-beta", "/tag/0.6", "/v0.6", "/tag/v0.6/x"] { assert_eq!(named(s), None, "{s}") }
    }
}
