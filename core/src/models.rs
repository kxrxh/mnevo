use serde::Serialize;

/// History-list metadata; original bytes are loaded only through `Store::read`.
#[derive(Debug, Serialize)]
pub struct Entry {
    pub id: i64,
    pub title: String,
    pub kind: String,
    pub raw_bytes: i64,
    pub stored_bytes: i64,
    pub has_thumbnail: bool,
}

/// A metadata page with a lookahead result for the next page.
#[derive(Debug, Serialize)]
pub struct Page {
    pub entries: Vec<Entry>,
    pub has_more: bool,
}

/// A pasteboard item index and format identifier, without its payload.
#[derive(Serialize)]
pub struct Representation {
    pub item: u32,
    pub kind: String,
}
