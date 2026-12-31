use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::ptr;
use std::slice;

use eko_core::engine::{list_devices, Engine, EqMode};
use eko_core::metadata::{read_cover, read_metadata, scan_music_folder, write_tags};
use eko_core::signal_path::{derive as derive_signal_path, SealInput};

pub struct EkoEngineHandle {
    engine: Engine,
}

unsafe fn cstr_to_string(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    CStr::from_ptr(ptr).to_str().ok().map(|s| s.to_owned())
}

fn string_to_cstr(s: String) -> *mut c_char {
    CString::new(s).map(|c| c.into_raw()).unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn eko_engine_new() -> *mut EkoEngineHandle {
    Box::into_raw(Box::new(EkoEngineHandle {
        engine: Engine::default(),
    }))
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_free(handle: *mut EkoEngineHandle) {
    if !handle.is_null() {
        let h = Box::from_raw(handle);
        h.engine.stop();
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_play_file(
    handle: *mut EkoEngineHandle,
    path: *const c_char,
) -> *mut c_char {
    if handle.is_null() {
        return ptr::null_mut();
    }
    let Some(path) = cstr_to_string(path) else {
        return ptr::null_mut();
    };
    let status = (*handle).engine.play(path);
    serde_json::to_string(&status)
        .map(string_to_cstr)
        .unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_play_url(
    handle: *mut EkoEngineHandle,
    url: *const c_char,
) -> *mut c_char {
    if handle.is_null() {
        return ptr::null_mut();
    }
    let Some(url) = cstr_to_string(url) else {
        return ptr::null_mut();
    };
    let status = (*handle).engine.play_url(url);
    serde_json::to_string(&status)
        .map(string_to_cstr)
        .unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_pause(handle: *mut EkoEngineHandle) {
    if !handle.is_null() {
        (*handle).engine.pause();
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_resume(handle: *mut EkoEngineHandle) {
    if !handle.is_null() {
        (*handle).engine.resume();
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_stop(handle: *mut EkoEngineHandle) {
    if !handle.is_null() {
        (*handle).engine.stop();
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_seek(handle: *mut EkoEngineHandle, secs: f64) {
    if !handle.is_null() {
        (*handle).engine.seek(secs);
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_set_volume(handle: *mut EkoEngineHandle, vol: f64) {
    if !handle.is_null() {
        (*handle).engine.set_volume(vol);
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_set_device(
    handle: *mut EkoEngineHandle,
    name: *const c_char,
) {
    if handle.is_null() {
        return;
    }
    let dev = cstr_to_string(name).filter(|s| !s.is_empty());
    (*handle).engine.set_device(dev);
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_set_eq(
    handle: *mut EkoEngineHandle,
    enabled: bool,
    preamp: f64,
    gains_ptr: *const f32,
    gains_len: usize,
) {
    if handle.is_null() {
        return;
    }
    let gains = if gains_ptr.is_null() || gains_len == 0 {
        vec![0.0; 10]
    } else {
        slice::from_raw_parts(gains_ptr, gains_len).to_vec()
    };
    (*handle).engine.set_eq(enabled, preamp, gains);
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_set_eq_mode(handle: *mut EkoEngineHandle, mode: i32) {
    if handle.is_null() {
        return;
    }
    let m = match mode {
        1 => EqMode::Parametric,
        _ => EqMode::Graphic,
    };
    (*handle).engine.set_eq_mode(m);
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_set_replaygain(
    handle: *mut EkoEngineHandle,
    has_gain: bool,
    gain_db: f32,
) {
    if handle.is_null() {
        return;
    }
    let rg = if has_gain { Some(gain_db) } else { None };
    (*handle).engine.set_replaygain(rg);
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_status_json(handle: *mut EkoEngineHandle) -> *mut c_char {
    if handle.is_null() {
        return ptr::null_mut();
    }
    match (*handle).engine.status() {
        Some(st) => serde_json::to_string(&st)
            .map(string_to_cstr)
            .unwrap_or(ptr::null_mut()),
        None => ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_engine_bands_json(handle: *mut EkoEngineHandle) -> *mut c_char {
    if handle.is_null() {
        return ptr::null_mut();
    }
    let bands = (*handle).engine.bands();
    serde_json::to_string(&bands)
        .map(string_to_cstr)
        .unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn eko_signal_path_json(input_json: *const c_char) -> *mut c_char {
    let Some(raw) = cstr_to_string(input_json) else {
        return ptr::null_mut();
    };
    let Ok(input) = serde_json::from_str::<SealInput>(&raw) else {
        return ptr::null_mut();
    };
    let path = derive_signal_path(&input);
    serde_json::to_string(&path)
        .map(string_to_cstr)
        .unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn eko_list_devices_json() -> *mut c_char {
    let devs = list_devices();
    serde_json::to_string(&devs)
        .map(string_to_cstr)
        .unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn eko_scan_music_folder_json(path: *const c_char) -> *mut c_char {
    let Some(path) = cstr_to_string(path) else {
        return ptr::null_mut();
    };
    match scan_music_folder(path) {
        Ok(tracks) => serde_json::to_string(&tracks)
            .map(string_to_cstr)
            .unwrap_or(ptr::null_mut()),
        Err(_) => string_to_cstr("[]".to_owned()),
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_read_metadata_json(path: *const c_char) -> *mut c_char {
    let Some(path) = cstr_to_string(path) else {
        return ptr::null_mut();
    };
    match read_metadata(path) {
        Ok(meta) => serde_json::to_string(&meta)
            .map(string_to_cstr)
            .unwrap_or(ptr::null_mut()),
        Err(_) => ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_read_cover_data_uri(path: *const c_char) -> *mut c_char {
    let Some(path) = cstr_to_string(path) else {
        return ptr::null_mut();
    };
    match read_cover(path) {
        Ok(Some(uri)) => string_to_cstr(uri),
        _ => ptr::null_mut(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_write_tags(
    path: *const c_char,
    title: *const c_char,
    artist: *const c_char,
    album: *const c_char,
) -> i32 {
    let Some(path) = cstr_to_string(path) else {
        return -1;
    };
    let title = cstr_to_string(title).unwrap_or_default();
    let artist = cstr_to_string(artist).unwrap_or_default();
    let album = cstr_to_string(album).unwrap_or_default();
    match write_tags(&path, &title, &artist, &album) {
        Ok(()) => 0,
        Err(_) => -1,
    }
}

#[no_mangle]
pub unsafe extern "C" fn eko_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}
