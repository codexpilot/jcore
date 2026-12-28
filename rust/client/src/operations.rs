//! Request encoding and collection queries use one bounded buffer per operation.
//! Keys and strings borrow the input only until the synchronous call returns.
use super::{Result, Tape};
use serde_json::value::RawValue;
use std::cmp::Ordering;

struct Reader<'a>(&'a [u8]);

impl<'a> Reader<'a> {
    fn take(&mut self, n: usize) -> Result<&'a [u8]> {
        let (bytes, rest) = self.0.split_at_checked(n).ok_or("truncated input")?;
        self.0 = rest;
        Ok(bytes)
    }

    fn byte(&mut self) -> Result<u8> {
        Ok(self.take(1)?[0])
    }

    fn count(&mut self) -> Result<u32> {
        Ok(u32::from_le_bytes(self.take(4)?.try_into().unwrap()))
    }

    fn int(&mut self) -> Result<i64> {
        Ok(i64::from_le_bytes(self.take(8)?.try_into().unwrap()))
    }

    fn text(&mut self) -> Result<&'a str> {
        let len = self.count()?;
        std::str::from_utf8(self.take(len as usize)?).map_err(|_| "invalid text")
    }

    fn key(&mut self) -> Result<Key<'a>> {
        let tag = self.byte()?;
        match tag {
            0 => Ok(Key::Null),
            1..=5 => Ok(Key::Extended(tag, self.text()?)),
            _ => Err("unknown key tag"),
        }
    }

    fn quoted(&mut self, output: &mut Vec<u8>) -> Result<()> {
        serde_json::to_writer(output, self.text()?).map_err(|_| "invalid string")
    }

    // Tags match the corresponding values in the response tape. Decimal
    // lexemes remain unquoted, preserving scale and arbitrary precision.
    fn json(&mut self, output: &mut Vec<u8>, depth: u8) -> Result<()> {
        if depth > 64 {
            return Err("nesting");
        }
        match self.byte()? {
            0 => output.extend_from_slice(b"null"),
            1 => serde_json::to_writer(output, &self.int()?).map_err(|_| "integer")?,
            3 => self.quoted(output)?,
            4 => output.extend_from_slice(b"false"),
            5 => output.extend_from_slice(b"true"),
            tag @ (6 | 7) => {
                let object = tag == 7;
                output.push(if object { b'{' } else { b'[' });
                for index in 0..self.count()? {
                    if index != 0 {
                        output.push(b',');
                    }
                    if object {
                        self.quoted(output)?;
                        output.push(b':');
                    }
                    self.json(output, depth + 1)?;
                }
                output.push(if object { b'}' } else { b']' });
            }
            8 => {
                let token = self.text()?;
                let number: &RawValue = serde_json::from_str(token).map_err(|_| "number")?;
                if !matches!(number.get().as_bytes()[0], b'-' | b'0'..=b'9') {
                    return Err("expected numeric token");
                }
                output.extend_from_slice(number.get().as_bytes());
            }
            _ => return Err("unknown value tag"),
        }
        Ok(())
    }
}

pub(super) fn encode(bytes: &[u8]) -> Result<Vec<u8>> {
    let mut reader = Reader(bytes);
    let mut output = Vec::with_capacity(bytes.len());
    reader.json(&mut output, 0)?;
    if !reader.0.is_empty() {
        return Err("trailing input");
    }
    Ok(output)
}

#[derive(Eq, PartialEq)]
enum Key<'a> {
    Number(i64),
    Text(&'a str),
    Extended(u8, &'a str),
    Null,
}

// BigInt and Numeric provide canonical base-10 strings without exponents.
// Compare integer widths first, then digits, ignoring fractional padding.
fn decimal_order(a: &str, b: &str) -> Ordering {
    fn parts(s: &str) -> (&str, &str) {
        let (whole, fraction) = s
            .trim_start_matches('-')
            .split_once('.')
            .unwrap_or((s.trim_start_matches('-'), ""));
        (whole, fraction.trim_end_matches('0'))
    }
    let negative = a.starts_with('-');
    if negative != b.starts_with('-') {
        return if negative {
            Ordering::Less
        } else {
            Ordering::Greater
        };
    }
    let (aw, af) = parts(a);
    let (bw, bf) = parts(b);
    let order = aw.len().cmp(&bw.len()).then(aw.cmp(bw)).then(af.cmp(bf));
    if negative { order.reverse() } else { order }
}

fn extended_order(at: u8, a: &str, bt: u8, b: &str) -> Ordering {
    match (at, bt) {
        (1, 1) | (2, 2) | (3, 3) => decimal_order(a, b),
        (4, 4) => {
            if let (Ok(x), Ok(y)) = (a.parse::<f64>(), b.parse::<f64>()) {
                return x.partial_cmp(&y).unwrap_or(Ordering::Equal);
            }
            a.cmp(b)
        }
        (1, 4) => {
            // Keep integer significance above 2^53 for mixed num values.
            if let (Ok(x), Ok(y)) = (a.parse::<i64>(), b.parse::<f64>()) {
                return i128::from(x)
                    .cmp(&(y as i128))
                    .then_with(|| 0.0_f64.partial_cmp(&y.fract()).unwrap_or(Ordering::Equal));
            }
            a.cmp(b)
        }
        (4, 1) => extended_order(bt, b, at, a).reverse(),
        _ => a.encode_utf16().cmp(b.encode_utf16()),
    }
}

impl Key<'_> {
    fn compare(&self, other: &Self) -> Ordering {
        match (self, other) {
            (Self::Extended(at, a), Self::Extended(bt, b)) => extended_order(*at, a, *bt, b),
            (Self::Number(a), Self::Number(b)) => a.cmp(b),
            // Dart compareTo uses UTF-16 code units, including surrogate pairs.
            (Self::Text(a), Self::Text(b)) => a.encode_utf16().cmp(b.encode_utf16()),
            (Self::Null, Self::Null) => Ordering::Equal,
            (Self::Null, _) => Ordering::Greater,
            (_, Self::Null) => Ordering::Less,
            _ => unreachable!("one sort type per batch"),
        }
    }
}

pub(super) fn collection(bytes: &[u8]) -> Result<Vec<u8>> {
    let mut reader = Reader(bytes);
    let kind = reader.byte()?;
    let descending = reader.byte()? != 0;
    let count = reader.count()?;
    let fields = reader.count()?;
    let needle = reader.text()?;
    if kind > 3 || (kind == 0 && needle.is_empty()) || count as usize > bytes.len() {
        return Err("invalid query");
    }
    let mut rows = Vec::new();
    let mut order = Tape::default();
    for index in 0..count {
        let mut matched = needle.is_empty();
        for _ in 0..fields {
            let value = reader.text()?;
            matched = matched || value.contains(needle);
        }
        if kind == 0 {
            if matched {
                order.u32(index);
            }
            continue;
        }
        let (id, key) = if kind == 3 {
            (reader.key()?, reader.key()?)
        } else {
            let id = Key::Number(reader.int()?);
            let key = match (reader.byte()?, kind) {
                (0, _) => Key::Null,
                (1, 1) => Key::Number(reader.int()?),
                (1, 2) => Key::Text(reader.text()?),
                _ => return Err("sort key"),
            };
            (id, key)
        };
        if matched {
            rows.push((key, id, index));
        }
    }
    if !reader.0.is_empty() {
        return Err("trailing input");
    }
    rows.sort_unstable_by(|(a, ai, ax), (b, bi, bx)| {
        let cmp = a.compare(b);
        let primary = if descending { cmp.reverse() } else { cmp };
        primary.then_with(|| ai.compare(bi)).then(ax.cmp(bx))
    });
    for (_, _, index) in rows {
        order.u32(index);
    }
    Ok(order.0)
}
