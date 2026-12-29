use axum::http::{HeaderMap, HeaderValue, header::AUTHORIZATION};
use jcore_server::auth::{Bcrypt, PasswordCheck, TokenFormat};

#[test]
fn issued_value_round_trips_only_in_its_namespace() {
    for prefix in ["", "with space", "comma,", "line\n", "ñ", "sha256:"] {
        assert!(TokenFormat::new(prefix).is_none());
    }
    let format = TokenFormat::new("auth-v2.").unwrap();
    let (value, key) = format.issue().unwrap();
    assert!(value.starts_with("auth-v2."));
    assert!(format.issue().unwrap().0 != value);
    assert!(format.parse(&value).unwrap().digest() == key.digest());
    assert!(format.parse(key.digest()).is_none());
    assert!(format.parse(&value).unwrap().into_digest() == key.digest());
    assert!(
        TokenFormat::new("auth-v1.")
            .unwrap()
            .parse(&value)
            .is_none()
    );
}

#[test]
fn lookup_key_covers_the_complete_canonical_value() {
    let format = TokenFormat::new("test.").unwrap();
    let token = format!("test.{}", "A".repeat(43));
    // Independent SHA-256/base64url fixture for a synthetic all-zero payload.
    assert_eq!(
        format.parse(&token).unwrap().digest(),
        "sha256:vPi5a8OQ9fo-YeJwACZXJtipwkn-UP4HFqO4RXZdGeY"
    );
    for tail in ["", "B", "+", "/", "=", " ", "AA", "A=", "é"] {
        assert!(
            format
                .parse(&format!("test.{}{tail}", "A".repeat(42)))
                .is_none()
        );
    }
}

#[test]
fn bearer_rejects_ambiguous_and_malformed_headers() {
    let format = TokenFormat::new("v1.").unwrap();
    let (value, key) = format.issue().unwrap();
    let mut headers = HeaderMap::new();
    assert!(format.bearer(&headers).is_none());
    for prefix in [
        "",
        "bearer ",
        "Basic ",
        "Bearer  ",
        " Bearer ",
        "Bearer a, Bearer ",
    ] {
        headers.insert(AUTHORIZATION, format!("{prefix}{value}").parse().unwrap());
        assert!(format.bearer(&headers).is_none());
    }
    headers.insert(
        AUTHORIZATION,
        HeaderValue::from_bytes(b"Bearer \xff").unwrap(),
    );
    assert!(format.bearer(&headers).is_none());
    let header: HeaderValue = format!("Bearer {value}").parse().unwrap();
    headers.insert(AUTHORIZATION, header.clone());
    assert!(format.bearer(&headers).unwrap().digest() == key.digest());
    headers.append(AUTHORIZATION, header);
    assert!(format.bearer(&headers).is_none());
}

#[test]
fn capacity_and_costs_are_caller_bounded() {
    assert!(Bcrypt::new(0, 4, 4..=5).is_none());
    assert!(Bcrypt::new(usize::MAX, 4, 4..=5).is_none());
    for range in [3..=5, 4..=32, 5..=6] {
        assert!(Bcrypt::new(1, 4, range).is_none());
    }
    let workers = Bcrypt::new(1, 12, 4..=16).unwrap();
    for header in ["$2a$04$", "$2b$12$", "$2y$16$"] {
        assert!(workers.supports(&format!("{header:A<60}")));
    }
    for header in [
        "$2x$04$", "$2b$03$", "$2y$17$", "$2b$+4$", "$2b$xx$", "$2b$12$!", "é",
    ] {
        assert!(!workers.supports(&format!("{header:A<60}")));
    }
}

#[tokio::test]
async fn verifies_accepted_versions_and_rehashes_only_after_a_match() {
    let workers = Bcrypt::new(1, 5, 4..=5).unwrap();
    let old = bcrypt::hash("current", 4).unwrap();
    for version in ["2a", "2b", "2y"] {
        let stored = old.replacen("2b", version, 1);
        assert!(matches!(
            workers
                .check("current".into(), Some(stored), None)
                .await
                .unwrap(),
            PasswordCheck::Verified
        ));
    }
    let result = workers
        .check("current".into(), Some(old), Some("new".into()))
        .await
        .unwrap();
    let PasswordCheck::Replace(hash) = result else {
        panic!("missing replacement")
    };
    assert!(hash.starts_with("$2b$05$"));
    assert!(bcrypt::verify("new", &hash).unwrap());
    assert!(!bcrypt::verify("current", &hash).unwrap());
}

#[tokio::test]
async fn missing_unsupported_and_mismatched_hashes_never_allow_replacement() {
    let workers = Bcrypt::new(1, 4, 4..=4).unwrap();
    for stored in [
        None,
        Some("current".to_owned()),
        Some(bcrypt::hash("different", 4).unwrap()),
        Some(bcrypt::hash("current", 5).unwrap()),
        Some(format!("{:A<60}", "$2b$04$")),
    ] {
        let result = workers
            .check("current".into(), stored, Some("new".into()))
            .await
            .unwrap();
        assert!(matches!(result, PasswordCheck::Invalid));
    }
}

#[tokio::test]
async fn full_length_utf8_passwords_are_never_silently_truncated() {
    let workers = Bcrypt::new(1, 4, 4..=4).unwrap();
    let current = "é".repeat(36);
    let hash = bcrypt::hash(&current, 4).unwrap();
    let result = workers
        .check(current.clone(), Some(hash.clone()), None)
        .await
        .unwrap();
    assert!(matches!(result, PasswordCheck::Verified));
    for invalid in [
        String::new(),
        "bad\0input".to_owned(),
        format!("{current}x"),
    ] {
        let result = workers
            .check(invalid.clone(), Some(hash.clone()), None)
            .await
            .unwrap();
        assert!(matches!(result, PasswordCheck::Invalid));
        let result = workers
            .check(current.clone(), Some(hash.clone()), Some(invalid))
            .await
            .unwrap();
        assert!(matches!(result, PasswordCheck::Invalid));
    }
}
