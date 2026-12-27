//! The caller owns each nonempty Rust allocation and must release it once.
//! Input is borrowed only during the synchronous call. No Dart handles cross.
use super::{MAX_INPUT, Result, decode, operations};
use std::{panic::catch_unwind, ptr, slice};

// Each application builds its own library. All isolates loading the same
// binary observe the same policy, without process-global mutable settings.
#[unsafe(no_mangle)]
pub extern "C" fn jcore_rust_only_v1() -> u8 {
    u8::from(cfg!(feature = "rust-only"))
}

#[repr(C)]
pub struct Buffer {
    pub data: *mut u8,
    pub len: usize,
}
fn owned(bytes: Vec<u8>) -> Buffer {
    let len = bytes.len();
    Buffer {
        data: Box::into_raw(bytes.into_boxed_slice()).cast::<u8>(),
        len,
    }
}
fn failure() -> Buffer {
    Buffer {
        data: ptr::null_mut(),
        len: 0,
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn jcore_alloc(len: usize) -> Buffer {
    if len == 0 || len > MAX_INPUT {
        return failure();
    }
    owned(vec![0; len])
}

unsafe fn process(input: *const u8, len: usize, run: fn(&[u8]) -> Result<Vec<u8>>) -> Buffer {
    if input.is_null() || len == 0 || len > MAX_INPUT {
        return failure();
    }
    catch_unwind(|| {
        // SAFETY: the Dart bridge keeps its input buffer alive for this call.
        let bytes = unsafe { slice::from_raw_parts(input, len) };
        run(bytes).map(owned).unwrap_or_else(|_| failure())
    })
    .unwrap_or_else(|_| failure())
}

/// # Safety
/// Pass an original allocation and its unchanged size exactly once, after
/// all consumers (including any Dart typed-list views) have finished.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn jcore_free(buffer: Buffer) {
    if !buffer.data.is_null() {
        let slice = ptr::slice_from_raw_parts_mut(buffer.data, buffer.len);
        // SAFETY: matching Box<[u8]> from owned() above.
        drop(unsafe { Box::from_raw(slice) });
    }
}

/// # Safety
/// Input must reference len readable bytes until this call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn jcore_decode(input: *const u8, len: usize) -> Buffer {
    // SAFETY: the caller supplies a live buffer under the contract above.
    unsafe { process(input, len, decode) }
}

/// # Safety
/// Input must reference len readable bytes until this call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn jcore_encode(input: *const u8, len: usize) -> Buffer {
    // SAFETY: the caller supplies a live buffer under the contract above.
    unsafe { process(input, len, operations::encode) }
}

/// # Safety
/// Input must reference len readable bytes until this call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn jcore_collection(input: *const u8, len: usize) -> Buffer {
    // SAFETY: the caller supplies a live buffer under the contract above.
    unsafe { process(input, len, operations::collection) }
}

/// # Safety
/// Input must reference len readable bytes until this call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn jcore_json(input: *const u8, len: usize) -> Buffer {
    // SAFETY: the caller supplies a live buffer under the contract above.
    unsafe { process(input, len, super::json) }
}
