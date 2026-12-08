use super::Store;
use std::path::Path;

mod capture;
mod history;
mod maintenance;
mod payload;
mod previews;
mod schema;
mod sql;

fn store() -> Store {
    Store::open(Path::new(":memory:")).unwrap()
}

fn insert(store: &mut Store, title: &str, bytes: &[u8]) -> i64 {
    store.begin(title, "Text").unwrap();
    store.add(0, "public.utf8-plain-text", bytes).unwrap();
    store.commit().unwrap()
}
