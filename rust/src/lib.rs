//! QueryX projection for JCore. The little-endian buffer is private to the
//! native Dart adapter. The HTTP wire format remains JSON.
mod ffi;
mod operations;

use serde::de::{MapAccess, Visitor};
use serde::{Deserialize, Deserializer};
use serde_json::value::RawValue;
use std::borrow::Cow;
use std::collections::{HashMap, HashSet};
use std::fmt;

const MAX_INPUT: usize = 16 * 1024 * 1024;
type Result<T> = std::result::Result<T, &'static str>;

// Derived struct visitors in Serde also accept positional JSON arrays.
// QueryX requires an object at each of these boundaries.
struct Object<T>(T);

impl<'de, T: Deserialize<'de>> Deserialize<'de> for Object<T> {
    fn deserialize<D: Deserializer<'de>>(d: D) -> std::result::Result<Self, D::Error> {
        struct AsMap<T>(std::marker::PhantomData<T>);
        impl<'de, T: Deserialize<'de>> Visitor<'de> for AsMap<T> {
            type Value = Object<T>;
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("object")
            }
            fn visit_map<A: MapAccess<'de>>(
                self,
                map: A,
            ) -> std::result::Result<Self::Value, A::Error> {
                T::deserialize(serde::de::value::MapAccessDeserializer::new(map)).map(Object)
            }
        }
        d.deserialize_map(AsMap(std::marker::PhantomData))
    }
}

impl<T> std::ops::Deref for Object<T> {
    type Target = T;
    fn deref(&self) -> &T {
        &self.0
    }
}

#[derive(Deserialize)]
struct Envelope<'a> {
    result: Object<Status>,
    #[serde(default, deserialize_with = "reject_parents", rename = "parents")]
    _parents: (),
    #[serde(borrow)]
    data: Vec<Vec<Row<'a>>>,
    meta: Vec<Vec<Object<Descriptor>>>,
    // Missing and explicit null have different meanings for pagination.
    #[serde(default, deserialize_with = "present_page")]
    pagination: Option<Page>,
}
#[derive(Deserialize)]
struct Status {
    message: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Descriptor {
    i: i64,
    c: String,
    n: String,
    t: u32,
    p: i64,
    dt: u32,
}

#[derive(Deserialize)]
struct Page {
    limit: i64,
    offset: i64,
    total: Option<i64>,
    has_more: Option<bool>,
}

fn reject_parents<'de, D: Deserializer<'de>>(_: D) -> std::result::Result<(), D::Error> {
    Err(serde::de::Error::custom("parents is unsupported"))
}

fn present_page<'de, D: Deserializer<'de>>(d: D) -> std::result::Result<Option<Page>, D::Error> {
    Object::<Page>::deserialize(d).map(|v| Some(v.0))
}

// Retain duplicate keys until validation and borrow unescaped keys and raw
// number tokens directly from the input. No f64 conversion or JSON DOM.
#[derive(Deserialize)]
#[serde(transparent)]
struct Key<'a>(#[serde(borrow)] Cow<'a, str>);
struct Row<'a>(Vec<(Cow<'a, str>, &'a RawValue)>);

impl<'de: 'a, 'a> Deserialize<'de> for Row<'a> {
    fn deserialize<D: Deserializer<'de>>(d: D) -> std::result::Result<Self, D::Error> {
        struct Fields;
        impl<'de> Visitor<'de> for Fields {
            type Value = Row<'de>;
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("row object")
            }
            fn visit_map<A: MapAccess<'de>>(
                self,
                mut map: A,
            ) -> std::result::Result<Row<'de>, A::Error> {
                let mut fields = Vec::new();
                while let Some(Key(k)) = map.next_key::<Key>()? {
                    fields.push((k, map.next_value::<&RawValue>()?));
                }
                Ok(Row(fields))
            }
        }
        d.deserialize_map(Fields)
    }
}

#[derive(Default)]
struct Tape(Vec<u8>);

impl Tape {
    fn byte(&mut self, b: u8) {
        self.0.push(b)
    }
    fn u32(&mut self, n: u32) {
        self.0.extend_from_slice(&n.to_le_bytes())
    }
    fn int(&mut self, n: i64) {
        self.0.extend_from_slice(&n.to_le_bytes())
    }
    // The 16 MiB cap on input bounds all individual counts and string lengths.
    fn text(&mut self, s: &str) {
        self.u32(s.len() as u32);
        self.0.extend_from_slice(s.as_bytes());
    }
    fn page(&mut self, page: Option<Page>) -> Result<()> {
        if let Some(p) = page {
            if p.limit < 0 || p.offset < 0 || p.total.is_some_and(|v| v < 0) {
                return Err("pagination");
            }
            self.byte(1);
            self.int(p.limit);
            self.int(p.offset);
            self.int(p.total.unwrap_or(-1));
            self.byte(match p.has_more {
                None => 0,
                Some(false) => 1,
                Some(true) => 2,
            });
        } else {
            self.byte(0)
        }
        Ok(())
    }

    fn group(&mut self, descriptors: &[Object<Descriptor>], rows: Vec<Row<'_>>) -> Result<()> {
        if descriptors.is_empty() {
            // System rows have no projection. Preserve wire order and row width.
            self.u32(0);
            self.u32(rows.len() as u32);
            for Row(entries) in rows {
                self.u32(entries.len() as u32);
                let mut keys = HashSet::new();
                for (key, value) in entries {
                    if !keys.insert(key) {
                        return Err("duplicate field");
                    }
                    self.cell(value, 0, 0)?;
                }
            }
            return Ok(());
        }
        let (model, fields) = descriptors.split_first().ok_or("missing model")?;
        if !(300000..400000).contains(&model.t) || model.p != 0 || model.dt != 0 {
            return Err("model");
        }
        let mut by_code = HashMap::new();
        let mut ids = HashSet::new();
        for (i, field) in fields.iter().enumerate() {
            if !(400000..500000).contains(&field.t)
                || field.p != model.i
                || !ids.insert(field.i)
                || by_code.insert(field.c.as_str(), i).is_some()
                || !supported(field.dt)
            {
                return Err("field");
            }
        }
        self.u32(descriptors.len() as u32);
        for d in descriptors {
            if d.i <= 0 || d.c.is_empty() {
                return Err("descriptor");
            }
            self.int(d.i);
            self.text(&d.c);
            self.text(&d.n);
            self.u32(d.t);
            self.int(d.p);
            self.u32(d.dt);
        }
        self.u32(rows.len() as u32);
        let mut slots = vec![None; fields.len()];
        for Row(entries) in rows {
            if entries.len() != fields.len() {
                return Err("row width");
            }
            for (k, v) in entries {
                let index = *by_code.get(k.as_ref()).ok_or("unregistered field")?;
                if slots[index].replace(v).is_some() {
                    return Err("duplicate field");
                }
            }
            for (slot, field) in slots.iter_mut().zip(fields) {
                self.cell(slot.take().ok_or("missing field")?, field.dt, 0)?;
            }
        }
        Ok(())
    }

    fn cell(&mut self, value: &RawValue, dt: u32, depth: u8) -> Result<()> {
        if depth > 64 {
            return Err("nesting");
        }
        let raw = value.get();
        let first = raw.as_bytes()[0];
        if raw == "null" {
            self.byte(0);
            return Ok(());
        }
        if first == b'[' {
            let values: Vec<&RawValue> = serde_json::from_str(raw).map_err(|_| "array")?;
            self.byte(6);
            self.u32(values.len() as u32);
            for item in values {
                self.cell(item, dt, depth + 1)?
            }
            return Ok(());
        }
        let numeric = matches!(first, b'-' | b'0'..=b'9');
        match dt {
            3 if numeric => {
                if raw.contains(['.', 'e', 'E']) {
                    self.byte(9);
                    self.text(raw);
                } else {
                    let n = raw.parse::<i64>().map_err(|_| "INT64 overflow")?;
                    self.byte(2);
                    self.int(n);
                }
            }
            20000..=29999 if numeric => {
                self.byte(8);
                self.text(raw);
            }
            3 | 20000..=29999 => return Err("expected JSON number"),
            7 if numeric => {
                self.byte(if raw.contains(['.', 'e', 'E']) { 8 } else { 10 });
                self.text(raw);
            }
            _ if numeric => {
                if let Ok(n) = raw.parse::<i64>() {
                    self.byte(1);
                    self.int(n);
                } else {
                    self.byte(11);
                    self.text(raw);
                }
            }
            _ => match first {
                b'{' => {
                    let Row(entries) = serde_json::from_str(raw).map_err(|_| "object")?;
                    self.byte(7);
                    self.u32(entries.len() as u32);
                    let mut keys = HashSet::new();
                    for (k, v) in &entries {
                        if dt == 7 && !keys.insert(k.as_ref()) {
                            return Err("duplicate JSON key");
                        }
                        self.text(k);
                        self.cell(v, dt, depth + 1)?;
                    }
                }
                b'"' => {
                    let Key(s) = serde_json::from_str(raw).map_err(|_| "string")?;
                    self.byte(3);
                    self.text(&s);
                }
                b't' | b'f' => self.byte(if first == b't' { 5 } else { 4 }),
                _ => return Err("value type"),
            },
        }
        Ok(())
    }
}

fn supported(dt: u32) -> bool {
    match dt {
        0..=8 | 10000..=20000 => true,
        20100..=29999 => dt % 100 <= (dt - 20000) / 100,
        _ => false,
    }
}

/// Stage one only. The Dart consumer finishes decimal and exponent validation
/// before it publishes any models. Never treat this tape as a validated record.
fn transcode(input: &[u8]) -> Result<Vec<u8>> {
    if input.is_empty() || input.len() > MAX_INPUT {
        return Err("input size");
    }
    let json = std::str::from_utf8(input).map_err(|_| "utf8")?;
    let Object(envelope): Object<Envelope> = serde_json::from_str(json).map_err(|_| "envelope")?;
    if envelope.result.message != "successfull"
        || envelope.data.is_empty()
        || envelope.meta.len() != envelope.data.len()
        || (envelope.meta.len() > 1 && envelope.meta.iter().any(Vec::is_empty))
    {
        return Err("group count or status");
    }
    let mut tape = Tape(Vec::with_capacity(input.len()));
    tape.0.extend_from_slice(b"JXP1");
    tape.page(envelope.pagination)?;
    tape.u32(envelope.data.len() as u32);
    for (group, meta) in envelope.data.into_iter().zip(envelope.meta) {
        tape.group(&meta, group)?;
    }
    Ok(tape.0)
}

// Untyped JSON is used by session, catalog and JUX option responses. Keep
// ordinary Dart number semantics for these endpoints without a projection.
fn json(input: &[u8]) -> Result<Vec<u8>> {
    let input = input.strip_prefix(b"\xef\xbb\xbf").unwrap_or(input);
    let text = std::str::from_utf8(input).map_err(|_| "utf8")?;
    let raw: &RawValue = serde_json::from_str(text).map_err(|_| "json")?;
    let mut tape = Tape(b"JXJ1".to_vec());
    match tape.cell(raw, 0, 0) {
        Ok(()) => Ok(tape.0),
        Err("nesting") => Ok(b"JXD1".to_vec()),
        Err(reason) => Err(reason),
    }
}

// Error responses can omit data and meta. Preserve their public error message.
fn decode(input: &[u8]) -> Result<Vec<u8>> {
    #[derive(Deserialize)]
    struct Report {
        result: Object<Status>,
    }
    let input = input.strip_prefix(b"\xef\xbb\xbf").unwrap_or(input);
    match transcode(input) {
        Ok(bytes) => Ok(bytes),
        Err("nesting") => Ok(b"JXD1".to_vec()),
        Err(reason) => {
            let mut tape = Tape(b"JXE1".to_vec());
            if let Ok(Object(Report { result })) = serde_json::from_slice(input)
                && result.message.starts_with("error-")
                && result.message.len() > 6
            {
                tape.text(&result.message);
            } else {
                tape.text(&format!("Invalid QueryX response: {reason}"));
            }
            Ok(tape.0)
        }
    }
}

#[cfg(test)]
mod tests;
