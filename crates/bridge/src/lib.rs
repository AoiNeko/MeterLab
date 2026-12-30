#![deny(unsafe_op_in_unsafe_fn)]

use meter_app::Service;
use serde_json::json;
use std::ffi::{c_char, CString};
use std::panic::catch_unwind;
use std::sync::{Mutex, OnceLock};

static SERVICE: OnceLock<Mutex<Service>> = OnceLock::new();
const LIMIT: usize = 65536;

#[no_mangle]
extern "C" fn meter_api_version() -> u32 {
    1
}

#[no_mangle]
unsafe extern "C" fn meter_request(bytes: *const u8, len: usize) -> *mut c_char {
    let fail = |code: &str| {
        json!({"v":1,"id":"","error":{"code":code,"message":"请求无效或内核运行异常"}}).to_string()
    };
    let result = catch_unwind(|| {
        if bytes.is_null() || len == 0 || len > LIMIT {
            return fail("INVALID_SIZE");
        }
        let input = unsafe { std::slice::from_raw_parts(bytes, len) };
        let Ok(mut service) = SERVICE
            .get_or_init(|| Mutex::new(Service::default()))
            .lock()
        else {
            return fail("KERNEL_UNAVAILABLE");
        };
        service.dispatch(input)
    })
    .unwrap_or_else(|_| fail("KERNEL_PANIC"));
    CString::new(result)
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
unsafe extern "C" fn meter_release(data: *mut c_char) {
    if !data.is_null() {
        drop(unsafe { CString::from_raw(data) });
    }
}
