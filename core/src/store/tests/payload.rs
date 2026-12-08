use super::{insert, store};
use crate::MAX_REPRESENTATION;
use rusqlite::params;

#[test]
fn memory_large_raw_formats_keep_item_boundaries() {
    let mut store = store();
    let image = vec![0x5a; 2 * 1024 * 1024];
    let other = vec![0x7d; 1024 * 1024 + 7];

    store.begin("Mixed", "Files").unwrap();
    store.add(0, "public.png", &image).unwrap();
    store.add(0, "public.rtf", b"{\\rtf1 exact}").unwrap();
    store.add(1, "public.png", &other).unwrap();
    store.add(2, "public.file-url", b"").unwrap();
    let id = store.commit().unwrap();

    assert_eq!(store.read(id, 0, "public.png").unwrap(), image);
    assert_eq!(store.read(id, 1, "public.png").unwrap(), other);
    assert_eq!(store.read(id, 0, "public.rtf").unwrap(), b"{\\rtf1 exact}");
    assert!(store.read(id, 2, "public.file-url").unwrap().is_empty());
    assert_eq!(store.representations(id).unwrap().len(), 4);
}

#[test]
fn memory_large_compressed_payload_preserves_pdf_compression() {
    let mut store = store();
    let mut bytes = vec![0; 4 * 1024 * 1024];
    let mut state = 0x4d6e_6576_6f20_2026_u64;
    for chunk in bytes[..2 * 1024 * 1024].chunks_mut(8) {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        chunk.copy_from_slice(&state.to_le_bytes());
    }

    store.begin("Compressible PDF", "Files").unwrap();
    store.add(0, "com.adobe.pdf", &bytes).unwrap();
    let id = store.commit().unwrap();
    let (codec, stored): (i32, i64) = store
        .db
        .query_row("SELECT codec,length(data) FROM reps", [], |row| {
            Ok((row.get(0)?, row.get(1)?))
        })
        .unwrap();
    assert_eq!(codec, 1);
    assert!(stored > 1024 * 1024 && stored < 3 * 1024 * 1024);
    assert_eq!(store.read(id, 0, "com.adobe.pdf").unwrap(), bytes);
}

#[test]
fn memory_large_blob_abort_preserves_previous_history() {
    let mut store = store();

    let previous = insert(&mut store, "Previous", b"keep");

    store.begin("Pending", "Image").unwrap();
    let pending = store.pending.as_ref().unwrap().id;
    store
        .add(0, "public.png", &vec![0x5a; 2 * 1024 * 1024])
        .unwrap();
    store.abort().unwrap();
    assert_eq!(store.list("", 0).unwrap().len(), 1);
    assert_eq!(
        store.read(previous, 0, "public.utf8-plain-text").unwrap(),
        b"keep"
    );
    assert!(store.read(pending, 0, "public.png").is_err());
    insert(&mut store, "Next", b"next");
    assert_eq!(store.list("", 0).unwrap().len(), 2);
}

#[test]
fn memory_validates_raw_size_before_fetching_payload() {
    let mut store = store();

    let id = insert(&mut store, "Corrupt", b"x");
    store
        .db
        .execute(
            "UPDATE reps SET raw_size=?1, data='not a blob'",
            [(MAX_REPRESENTATION + 1) as i64],
        )
        .unwrap();
    let error = store.read(id, 0, "public.utf8-plain-text").unwrap_err();
    assert!(error.to_string().contains("stored item exceeds size limit"));
}

#[test]
fn memory_rejects_oversized_stored_blob_before_fetching_it() {
    let mut store = store();

    let id = insert(&mut store, "Corrupt", b"x");
    store
        .db
        .execute(
            "UPDATE reps SET data=zeroblob(?1)",
            [(MAX_REPRESENTATION + 1) as i64],
        )
        .unwrap();
    let error = store.read(id, 0, "public.utf8-plain-text").unwrap_err();
    assert!(error
        .to_string()
        .contains("stored payload exceeds size limit"));
}

#[test]
fn memory_rejects_corrupt_large_compressed_payloads() {
    let mut store = store();
    let bytes = vec![0x5a; 2 * 1024 * 1024];

    store.begin("Compressed", "Rich text").unwrap();
    store.add(0, "public.rtf", &bytes).unwrap();
    let id = store.commit().unwrap();
    let encoded: Vec<u8> = store
        .db
        .query_row("SELECT data FROM reps", [], |row| row.get(0))
        .unwrap();
    assert_eq!(store.read(id, 0, "public.rtf").unwrap(), bytes);
    for size in [0, bytes.len() - 1, bytes.len() + 1] {
        store
            .db
            .execute("UPDATE reps SET raw_size=?1", [size as i64])
            .unwrap();
        assert!(store.read(id, 0, "public.rtf").is_err());
    }
    for data in [
        encoded[..encoded.len() - 1].to_vec(),
        [
            encoded.as_slice(),
            zstd::bulk::compress(b"extra", 1).unwrap().as_slice(),
        ]
        .concat(),
        [encoded.as_slice(), b"invalid trailing bytes"].concat(),
    ] {
        store
            .db
            .execute(
                "UPDATE reps SET raw_size=?1,data=?2",
                params![bytes.len() as i64, data],
            )
            .unwrap();
        assert!(store.read(id, 0, "public.rtf").is_err());
    }
}

#[test]
fn memory_small_and_empty_payloads_roundtrip_and_bad_metadata_fails() {
    let mut store = store();

    for size in [0, 1, 255, 256, 1024 * 1024 - 1, 1024 * 1024] {
        let bytes = vec![0x5a; size];
        store.begin("Raw", "Image").unwrap();
        store.add(0, "public.png", &bytes).unwrap();
        let id = store.commit().unwrap();

        assert_eq!(store.read(id, 0, "public.png").unwrap(), bytes);
    }
    let id = store.list("", 0).unwrap()[0].id;
    store
        .db
        .execute("UPDATE reps SET codec=17 WHERE clip_id=?1", [id])
        .unwrap();
    assert!(store
        .read(id, 0, "public.png")
        .unwrap_err()
        .to_string()
        .contains("unknown compression format"));
    store
        .db
        .execute(
            "UPDATE reps SET codec=0,raw_size=raw_size-1 WHERE clip_id=?1",
            [id],
        )
        .unwrap();
    assert!(store.read(id, 0, "public.png").is_err());
}
