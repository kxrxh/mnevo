//! On-disk clipboard history, lossless payload storage, and the C bridge used by macOS.

mod error;
mod ffi;
mod models;
mod store;
mod text;

pub use error::Error;
pub use models::{Entry, HistoryCursor, Page, Representation};
pub use store::Store;
pub use text::html_plain;

pub type Result<T> = std::result::Result<T, Error>;
pub const MAX_REPRESENTATION: usize = 64 * 1024 * 1024;
