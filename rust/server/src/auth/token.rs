use axum::http::{HeaderMap, header::AUTHORIZATION};
use base64::prelude::{BASE64_URL_SAFE_NO_PAD as URL, Engine as _};
use sha2::{Digest, Sha256};

/// An application-selected namespace followed by 32 random bytes in unpadded base64url.
#[derive(Clone, Copy)]
pub struct TokenFormat<'a> {
    prefix: &'a str,
}

/// A lookup key derived from a well-formed token. Possession of this key
/// alone does not establish an authenticated session.
pub struct SessionKey(String);

impl SessionKey {
    fn derive(token: &str) -> Self {
        let mut key = String::with_capacity("sha256:".len() + 43);
        key.push_str("sha256:");
        URL.encode_string(Sha256::digest(token.as_bytes()), &mut key);
        Self(key)
    }

    /// Use this value for storage and lookup. Keep it out of logs and responses.
    pub fn digest(&self) -> &str {
        &self.0
    }

    /// Transfer the storage key to an owned query parameter without copying it.
    pub fn into_digest(self) -> String {
        self.0
    }
}

impl<'a> TokenFormat<'a> {
    /// Accept a nonempty ASCII prefix using letters, digits, dots, hyphens and underscores.
    pub fn new(prefix: &'a str) -> Option<Self> {
        (!prefix.is_empty()
            && prefix
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'.' | b'-' | b'_')))
        .then_some(Self { prefix })
    }

    /// Generate a fresh bearer value for one-time delivery and its storage key.
    pub fn issue(self) -> Result<(String, SessionKey), getrandom::Error> {
        let mut bytes = [0; 32];
        getrandom::fill(&mut bytes)?;
        let mut token = String::with_capacity(self.prefix.len() + 43);
        token.push_str(self.prefix);
        URL.encode_string(bytes, &mut token);
        let key = SessionKey::derive(&token);
        Ok((token, key))
    }

    /// Require the configured prefix and a canonical encoding, including trailing bits.
    pub fn parse(self, token: &str) -> Option<SessionKey> {
        let encoded = token.strip_prefix(self.prefix)?;
        if encoded.len() != 43 || URL.decode_slice(encoded, &mut [0; 32]).ok()? != 32 {
            return None;
        }
        Some(SessionKey::derive(token))
    }

    /// Accept exactly one Authorization header with the literal scheme `Bearer `.
    pub fn bearer(self, headers: &HeaderMap) -> Option<SessionKey> {
        let mut values = headers.get_all(AUTHORIZATION).iter();
        let value = values.next()?.to_str().ok()?;
        if values.next().is_some() {
            return None;
        }
        self.parse(value.strip_prefix("Bearer ")?)
    }
}
