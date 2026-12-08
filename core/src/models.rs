use serde::{Deserialize, Serialize};

/// History-list metadata; original bytes are loaded only through `Store::read`.
#[derive(Debug, Serialize)]
pub struct Entry {
    pub id: i64,
    pub title: String,
    pub kind: String,
    pub raw_bytes: i64,
    pub stored_bytes: i64,
    pub has_thumbnail: bool,
    pub pinned: bool,
    pub custom_title: Option<String>,
}

/// A stable keyset boundary, independent of whether the cursor row still exists.
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct HistoryCursor {
    pub pinned: bool,
    pub id: i64,
}

/// A metadata page with a lookahead result for the next page.
#[derive(Debug, Serialize)]
pub struct Page {
    pub entries: Vec<Entry>,
    pub has_more: bool,
    pub next_cursor: Option<HistoryCursor>,
}

/// A pasteboard item index and format identifier, without its payload.
#[derive(Serialize)]
pub struct Representation {
    pub item: u32,
    pub kind: String,
}
