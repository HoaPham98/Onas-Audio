#![allow(non_camel_case_types, dead_code)]

use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int, c_void};

pub const AUDIOCPP_OK: c_int = 0;

#[repr(C)]
pub struct audiocpp_registry {
    _private: [u8; 0],
}

#[repr(C)]
pub struct audiocpp_model {
    _private: [u8; 0],
}

#[repr(C)]
pub struct audiocpp_session {
    _private: [u8; 0],
}

#[repr(C)]
pub struct audiocpp_options {
    _private: [u8; 0],
}

#[repr(C)]
pub struct audiocpp_request {
    _private: [u8; 0],
}

#[repr(C)]
pub struct audiocpp_result {
    _private: [u8; 0],
}

#[repr(C)]
pub struct audiocpp_event {
    _private: [u8; 0],
}

#[repr(C)]
pub struct audiocpp_model_config {
    pub family_hint: *const c_char,
    pub config_id: *const c_char,
    pub weight_id: *const c_char,
    pub model_spec_override: *const c_char,
}

#[repr(C)]
pub struct audiocpp_backend_config {
    pub backend: *const c_char,
    pub device: c_int,
    pub threads: c_int,
}

pub type audiocpp_stream_event_callback =
    Option<unsafe extern "C" fn(event: *const audiocpp_event, user_data: *mut c_void)>;

extern "C" {
    pub fn audiocpp_abi_version() -> u32;
    pub fn audiocpp_build_version() -> *const c_char;
    pub fn audiocpp_last_error() -> *const c_char;
    pub fn audiocpp_status_string(status: c_int) -> *const c_char;

    pub fn audiocpp_options_create() -> *mut audiocpp_options;
    pub fn audiocpp_options_set(
        options: *mut audiocpp_options,
        key: *const c_char,
        value: *const c_char,
    ) -> c_int;
    pub fn audiocpp_options_free(options: *mut audiocpp_options);

    pub fn audiocpp_registry_create(
        config_path: *const c_char,
        out_registry: *mut *mut audiocpp_registry,
    ) -> c_int;
    pub fn audiocpp_registry_free(registry: *mut audiocpp_registry);

    pub fn audiocpp_model_load(
        registry: *mut audiocpp_registry,
        model_path: *const c_char,
        config: *const audiocpp_model_config,
        options: *const audiocpp_options,
        out_model: *mut *mut audiocpp_model,
    ) -> c_int;
    pub fn audiocpp_model_free(model: *mut audiocpp_model);

    pub fn audiocpp_session_create(
        model: *const audiocpp_model,
        task: *const c_char,
        mode: *const c_char,
        backend_config: *const audiocpp_backend_config,
        options: *const audiocpp_options,
        out_session: *mut *mut audiocpp_session,
    ) -> c_int;
    pub fn audiocpp_session_free(session: *mut audiocpp_session);

    pub fn audiocpp_request_create() -> *mut audiocpp_request;
    pub fn audiocpp_request_free(request: *mut audiocpp_request);
    pub fn audiocpp_request_set_text(
        request: *mut audiocpp_request,
        text: *const c_char,
        language: *const c_char,
    ) -> c_int;
    pub fn audiocpp_request_set_option(
        request: *mut audiocpp_request,
        key: *const c_char,
        value: *const c_char,
    ) -> c_int;

    pub fn audiocpp_result_free(result: *mut audiocpp_result);
    pub fn audiocpp_result_audio(
        result: *const audiocpp_result,
        out_samples: *mut *const f32,
        out_frames: *mut usize,
        out_sample_rate: *mut c_int,
        out_channels: *mut c_int,
    ) -> c_int;

    pub fn audiocpp_stream_set_event_callback(
        session: *mut audiocpp_session,
        callback: audiocpp_stream_event_callback,
        user_data: *mut c_void,
    ) -> c_int;
    pub fn audiocpp_stream_start(
        session: *mut audiocpp_session,
        request: *const audiocpp_request,
    ) -> c_int;
    pub fn audiocpp_stream_finish(
        session: *mut audiocpp_session,
        out_result: *mut *mut audiocpp_result,
    ) -> c_int;
    pub fn audiocpp_stream_reset(session: *mut audiocpp_session) -> c_int;

    pub fn audiocpp_event_as_result(event: *const audiocpp_event) -> *const audiocpp_result;
}

pub fn last_error_string(status: c_int) -> String {
    unsafe {
        let status_ptr = audiocpp_status_string(status);
        let status_str = if status_ptr.is_null() {
            "unknown"
        } else {
            CStr::from_ptr(status_ptr).to_str().unwrap_or("unknown")
        };
        let err_ptr = audiocpp_last_error();
        let err_str = if err_ptr.is_null() {
            ""
        } else {
            CStr::from_ptr(err_ptr).to_str().unwrap_or("")
        };
        if err_str.is_empty() {
            status_str.to_string()
        } else {
            format!("{status_str}: {err_str}")
        }
    }
}

pub fn c_string(s: &str) -> Result<CString, String> {
    CString::new(s).map_err(|e| format!("interior NUL in string: {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn abi_version_is_at_least_0_5() {
        let ver = unsafe { audiocpp_abi_version() };
        let major = ver >> 16;
        let minor = (ver >> 8) & 0xff;
        assert_eq!(major, 0, "unexpected ABI major version");
        assert!(minor >= 5, "expected ABI minor >= 5, got {minor}");
    }
}
