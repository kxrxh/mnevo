use super::{insert, store};

#[test]
fn search_matches_words_in_any_order_and_handles_url_punctuation() {
    let mut store = store();

    insert(
        &mut store,
        "Notes",
        b"orchard tea https://github.com/project",
    );

    assert_eq!(store.list("tea orchard", 0).unwrap().len(), 1);
    assert_eq!(store.list("github.com/proj", 0).unwrap().len(), 1);
}

#[test]
fn repeated_words_do_not_bloat_the_search_index() {
    let mut store = store();

    insert(&mut store, "Notes", "orchard ".repeat(10000).as_bytes());
    let bytes: i64 = store
        .db
        .query_row("SELECT SUM(length(block)) FROM search_data", [], |row| {
            row.get(0)
        })
        .unwrap();
    assert!(
        bytes < 8192,
        "one repeated search term used {bytes} index bytes"
    );
}

#[test]
fn finds_body_text_without_loading_payloads() {
    let mut store = store();

    insert(&mut store, "Generic title", b"a secret orchard phrase");

    assert_eq!(store.list("orchard", 0).unwrap().len(), 1);
}

#[test]
fn treats_search_syntax_as_literal_user_input() {
    let mut store = store();

    insert(&mut store, "Test", b"hello orchard");

    assert_eq!(store.list("orchard\" OR nonexistent*", 0).unwrap().len(), 0);
}

#[test]
fn bounds_results_and_pages_without_skipping_entries() {
    let mut store = store();

    for i in 0..125 {
        insert(
            &mut store,
            &format!("Item {i}"),
            format!("body {i}").as_bytes(),
        );
    }
    let first = store.list("", 0).unwrap();
    assert_eq!(first.len(), 50);
    let next = store.list("", first.last().unwrap().id).unwrap();
    assert_eq!(next.len(), 50);
    assert!(!next
        .iter()
        .any(|entry| first.iter().any(|previous| previous.id == entry.id)));
}

#[test]
fn paging_reports_exact_boundaries_without_skipping_or_repeating_entries() {
    for count in [0, 49, 50, 51, 100, 101] {
        let mut store = store();

        let mut expected = (0..count)
            .map(|index| {
                insert(
                    &mut store,
                    &format!("Item {index}"),
                    format!("body {index}").as_bytes(),
                )
            })
            .collect::<Vec<_>>();
        expected.reverse();
        let mut before = 0;
        let mut seen = Vec::new();
        loop {
            let remaining = count - seen.len();
            let page = store.list_page("", before).unwrap();
            let ids = page
                .entries
                .iter()
                .map(|entry| entry.id)
                .collect::<Vec<_>>();
            assert_eq!(ids.len(), remaining.min(50), "history count {count}");
            assert_eq!(page.has_more, remaining > 50, "history count {count}");
            assert_eq!(
                store
                    .list("", before)
                    .unwrap()
                    .iter()
                    .map(|entry| entry.id)
                    .collect::<Vec<_>>(),
                ids,
                "legacy list changed for history count {count}"
            );
            seen.extend(ids);
            if !page.has_more {
                if let Some(last) = page.entries.last() {
                    let end = store.list_page("", last.id).unwrap();
                    assert!(end.entries.is_empty() && !end.has_more);
                }
                break;
            }
            before = page.entries.last().unwrap().id;
        }
        assert_eq!(seen, expected, "history count {count}");
    }
}

#[test]
fn paging_lookahead_counts_filtered_matches_instead_of_interleaved_rows() {
    let mut store = store();
    let mut expected = Vec::new();
    for index in 0..153 {
        let matches = index % 3 == 0;
        let text = if matches {
            format!("orchard marker {index}")
        } else {
            format!("other content {index}")
        };
        let id = insert(&mut store, &format!("Item {index}"), text.as_bytes());
        if matches {
            expected.push(id);
        }
    }
    expected.reverse();
    let first = store.list_page("marker orchard", 0).unwrap();
    assert_eq!(first.entries.len(), 50);
    assert!(first.has_more);
    let last = store
        .list_page("marker orchard", first.entries.last().unwrap().id)
        .unwrap();
    assert_eq!(last.entries.len(), 1);
    assert!(!last.has_more);
    let seen = first
        .entries
        .iter()
        .chain(&last.entries)
        .map(|entry| entry.id)
        .collect::<Vec<_>>();
    assert_eq!(seen, expected);
    for query in ["missing", "---"] {
        let empty = store.list_page(query, 0).unwrap();
        assert!(empty.entries.is_empty() && !empty.has_more);
    }
}

#[test]
fn search_combines_name_items_files_and_late_text() {
    let mut store = store();
    store.begin("First", "Files").unwrap();
    store
        .add(0, "public.file-url", b"file:///tmp/first.jpg")
        .unwrap();
    store
        .add(1, "public.file-url", b"file:///tmp/Summer%20Orchard.jpg")
        .unwrap();
    let text = format!(
        "{}überraschung {}",
        "apple ".repeat(43690),
        "blue ".repeat(120000)
    );
    store
        .add(2, "public.utf8-plain-text", text.as_bytes())
        .unwrap();
    store.add(3, "public.utf8-plain-text", b"tea").unwrap();
    let id = store.commit().unwrap();
    store.rename(id, "Grocery").unwrap();
    for q in [
        "grocery tea",
        "orchard",
        "apple blue tea",
        "überraschung",
        "first summer grocery",
    ] {
        let page = store.list(q, 0).unwrap();
        assert_eq!(page.iter().map(|e| e.id).collect::<Vec<_>>(), [id], "{q}");
    }
    assert!(store.list("grocery absent", 0).unwrap().is_empty());
    assert_eq!(
        store.read(id, 2, "public.utf8-plain-text").unwrap(),
        text.as_bytes()
    );
}

#[test]
fn search_pages_deduplicate_representations_and_names() {
    let mut store = store();
    for i in 0..103 {
        store.begin("Match", "Text").unwrap();
        store
            .add(0, "public.utf8-plain-text", format!("match {i}").as_bytes())
            .unwrap();
        store.add(1, "public.utf8-plain-text", b"match").unwrap();
        let id = store.commit().unwrap();
        if i % 4 == 0 {
            store.rename(id, "Match").unwrap();
        }
    }
    let mut cursor = None;
    loop {
        let wanted = store.page_after("", cursor).unwrap();
        let actual = store.page_after("mat", cursor).unwrap();
        assert_eq!(
            actual.entries.iter().map(|e| e.id).collect::<Vec<_>>(),
            wanted.entries.iter().map(|e| e.id).collect::<Vec<_>>()
        );
        assert_eq!(actual.next_cursor, wanted.next_cursor);
        cursor = actual.next_cursor;
        if cursor.is_none() {
            break;
        }
    }
}

#[test]
fn search_intersects_sparse_matches_across_pin_and_page_boundaries() {
    let mut store = store();
    let mut expected = Vec::new();
    for i in 0..490 {
        let a = i % 2 == 0;
        let b = i % 3 == 0;
        let c = i % 5 != 0;
        let pinned = i % 4 == 0;
        store.begin("clip", "Text").unwrap();
        let body = format!("{} {i}", if a { "alpha" } else { "none" });
        store
            .add(0, "public.utf8-plain-text", body.as_bytes())
            .unwrap();
        if b {
            store.add(1, "public.utf8-plain-text", b"beta").unwrap();
        }
        let id = store.commit().unwrap();
        if c {
            store.rename(id, "Gamma").unwrap();
        }
        store.set_pinned(id, pinned).unwrap();
        if a && b && c {
            expected.push((pinned, id));
        }
    }
    expected.sort_unstable_by(|a, b| b.cmp(a));
    let mut seen = Vec::new();
    let mut cursor = None;
    loop {
        let page = store.page_after("gamma ALP beta alp", cursor).unwrap();
        seen.extend(page.entries.iter().map(|e| (e.pinned, e.id)));
        cursor = page.next_cursor;
        if cursor.is_none() {
            break;
        }
    }
    assert_eq!(seen, expected);
}

#[test]
fn indexing_long_words_keeps_their_prefix_and_following_tokens() {
    let mut store = store();
    let data = format!("{} ending", "á".repeat(300_000));
    let id = insert(&mut store, "test", data.as_bytes());
    assert_eq!(store.list("ááá ending", 0).unwrap()[0].id, id);
    assert_eq!(
        store.read(id, 0, "public.utf8-plain-text").unwrap(),
        data.as_bytes()
    );
}
