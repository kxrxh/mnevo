use serde::Serialize;

#[derive(Debug, Serialize)]
pub struct Entry {
    pub id: i64,
    pub title: String,
    pub kind: String,
    pub raw_bytes: i64,
    pub stored_bytes: i64,
    pub has_thumbnail: bool,
}
#[derive(Debug, Serialize)]
pub struct Page {
    pub entries: Vec<Entry>,
    pub has_more: bool,
}
#[derive(Serialize)]
pub struct Representation {
    pub item: u32,
    pub kind: String,
}
