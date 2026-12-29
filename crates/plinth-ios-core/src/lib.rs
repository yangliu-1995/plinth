//! Native iOS bridge to Plinth's editing and Markdown cores.

mod document;
mod preview;

#[allow(
    unsafe_code,
    reason = "C ABI uses foreign slices and opaque native handles"
)]
mod ffi;

pub use ffi::*;
