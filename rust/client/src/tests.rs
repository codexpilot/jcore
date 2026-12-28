use super::*;

fn sample(row: &str, dt: u32) -> String {
    format!(
        r#"{{"data":[[{row}]],"meta":[[{{"i":1,"c":"m","n":"M","t":300000,"p":0,"dt":0}},{{"i":2,"c":"x","n":"X","t":400000,"p":1,"dt":{dt}}}]],"result":{{"message":"successfull"}}}}"#
    )
}

#[test]
fn rejects_wrong_projection_and_silent_overwrite() {
    for row in [
        r#"{}"#,
        r#"{"z":2}"#,
        r#"{"x":2,"z":3}"#,
        r#"{"x":2,"x":3}"#,
    ] {
        assert!(transcode(sample(row, 3).as_bytes()).is_err());
    }
    let good = sample(r#"{"x":null}"#, 3);
    assert!(transcode(good.as_bytes()).is_ok());
    for bad in [
        good.replace("\"p\":1", "\"p\":3"),
        good.replace("successfull", "error-test"),
        format!("{good}[]"),
        good.replace("\"data\":", "\"pagination\":null,\"data\":"),
    ] {
        assert!(transcode(bad.as_bytes()).is_err());
    }
}

#[test]
fn numeric_tokens_never_go_through_floats() {
    let raw = "12345678901234567890.0000012300";
    let output = transcode(sample(&format!(r#"{{"x":{raw}}}"#), 20000).as_bytes()).unwrap();
    assert!(output.ends_with(raw.as_bytes()));
    assert!(transcode(sample(r#"{"x":9223372036854775808}"#, 3).as_bytes()).is_err());
    assert!(transcode(sample(r#"{"x":-9223372036854775808}"#, 3).as_bytes()).is_ok());
    assert!(transcode(sample(r#"{"x":"42"}"#, 3).as_bytes()).is_err());
    assert!(transcode(sample(r#"{"x":42.0}"#, 1).as_bytes()).is_ok());
}

#[test]
fn rejects_duplicate_escaped_keys_inside_json() {
    assert!(transcode(sample(r#"{"x":{"a":1,"\u0061":2}}"#, 7).as_bytes()).is_err());
}

#[test]
fn bounds_and_utf8() {
    assert!(transcode(&[0xff]).is_err());
    assert!(ffi::jcore_alloc(MAX_INPUT + 1).data.is_null());
    assert!(ffi::jcore_alloc(0).data.is_null());
    // SAFETY: no bytes are read for a null buffer.
    assert!(
        unsafe { ffi::jcore_decode(std::ptr::null(), 0) }
            .data
            .is_null()
    );
}

#[test]
fn requires_maps_and_preserves_server_errors() {
    let body = sample(r#"{"x":1}"#, 3);
    for bad in [
        body.replace(r#"{"message":"successfull"}"#, r#"["successfull"]"#),
        body.replace(r#""data":"#, r#""pagination":[20,0,0,false],"data":"#),
        body.replace(
            r#"{"i":1,"c":"m","n":"M","t":300000,"p":0,"dt":0}"#,
            r#"[1,"m","M",300000,0,0]"#,
        ),
        body.replace(r#""meta":"#, r#""parents":null,"meta":"#),
    ] {
        assert!(transcode(bad.as_bytes()).is_err());
    }
    let error = decode(br#"{"result":{"message":"error-denied"}}"#).unwrap();
    assert!(error.starts_with(b"JXE1"));
    assert!(error.ends_with(b"error-denied"));
}

#[test]
fn encode_preserves_decimal_scale_and_rejects_invalid_buffers() {
    let mut request = Tape(vec![7]);
    request.u32(1);
    request.text("price");
    request.byte(8);
    request.text("123456789012345678.00200");
    assert_eq!(
        operations::encode(&request.0).unwrap(),
        br#"{"price":123456789012345678.00200}"#
    );
    for len in 0..request.0.len() {
        assert!(operations::encode(&request.0[..len]).is_err());
    }
    for invalid in ["-1,2", "null", "true", "{}", "[]", "12."] {
        let mut token = Tape(vec![8]);
        token.text(invalid);
        assert!(operations::encode(&token.0).is_err());
    }
    request.byte(0);
    assert!(operations::encode(&request.0).is_err());
}

#[test]
fn collection_filters_and_keeps_id_order_for_equal_descending_keys() {
    let mut batch = Tape(vec![1, 1]);
    batch.u32(4);
    batch.u32(1);
    batch.text("a");
    for (id, text, amount) in [
        (3, "tea", 6),
        (1, "water", 6),
        (2, "milk", 7),
        (4, "tea", 5),
    ] {
        batch.text(text);
        batch.int(id);
        batch.byte(1);
        batch.int(amount);
    }
    let order = operations::collection(&batch.0).unwrap();
    assert_eq!(order, [1_u32, 0, 3].map(u32::to_le_bytes).concat());
    for len in 0..batch.0.len() {
        assert!(operations::collection(&batch.0[..len]).is_err());
    }
    batch.byte(1);
    assert!(operations::collection(&batch.0).is_err());
}

#[test]
fn shared_queryx_contracts() {
    use serde_json::Value;
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../contracts/queryx");
    let cases: Vec<Value> =
        serde_json::from_slice(&std::fs::read(root.join("cases.json")).unwrap()).unwrap();
    assert!(!cases.is_empty());
    for case in cases {
        let file = case["file"].as_str().unwrap();
        let bytes = std::fs::read(root.join(file)).unwrap();
        let actual = decode(&bytes).unwrap();
        if case["reject"] == true {
            assert!(transcode(&bytes).is_err(), "{file}");
            assert!(actual.starts_with(b"JXE1"), "{file}");
            continue;
        }
        if let Some(message) = case["error"].as_str() {
            let mut error = Tape(b"JXE1".to_vec());
            error.text(message);
            assert_eq!(actual, error.0, "{file}");
            continue;
        }

        // The shared cases describe wire values, never the private FFI format.
        // Construct the expected lanes independently of row key order.
        let groups = case["groups"].as_array().unwrap();
        let envelope: Object<Envelope> = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(envelope.meta.len(), groups.len(), "{file}");
        let mut expected = Tape(b"JXP1".to_vec());
        expected.byte(0); // Unpaged
        expected.u32(groups.len() as u32);
        for (group, descriptors) in groups.iter().zip(&envelope.meta) {
            let fields = group["fields"].as_array().unwrap();
            assert_eq!(group["model"], descriptors[0].i, "{file}");
            assert_eq!(fields.len() + 1, descriptors.len(), "{file}");
            for (field, descriptor) in fields.iter().zip(&descriptors[1..]) {
                assert_eq!(field, &descriptor.c, "{file}");
            }
            expected.u32(descriptors.len() as u32);
            for d in descriptors {
                expected.int(d.i);
                expected.text(&d.c);
                expected.text(&d.n);
                expected.u32(d.t);
                expected.int(d.p);
                expected.u32(d.dt);
            }
            let rows = group["rows"].as_array().unwrap();
            expected.u32(rows.len() as u32);
            for row in rows {
                let cells = row.as_array().unwrap();
                assert_eq!(cells.len(), fields.len(), "{file}");
                for (field, cell) in fields.iter().zip(cells) {
                    match (field.as_str().unwrap(), cell.as_str()) {
                        (_, None) if cell.is_null() => expected.byte(0),
                        ("i" | "mxi", Some(id)) => {
                            expected.byte(2);
                            expected.int(id.parse().unwrap());
                        }
                        ("amount", Some(decimal)) => {
                            expected.byte(8);
                            expected.text(decimal);
                        }
                        _ => panic!("unknown expected cell in {file}"),
                    }
                }
            }
        }
        assert_eq!(actual, expected.0, "{file}");
    }
}
