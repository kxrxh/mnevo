use super::{insert, store};

#[test]
fn search_matches_words_in_any_order_and_handles_url_punctuation() {
    let mut s = store();
    insert(&mut s, "Notes", b"orchard tea https://github.com/project");
    assert_eq!(s.list("tea orchard", 0).unwrap().len(), 1);
    assert_eq!(s.list("github.com/proj", 0).unwrap().len(), 1);
}

#[test]
fn repeated_words_do_not_bloat_the_search_index() {
    let mut s = store();
    insert(&mut s, "Notes", "orchard ".repeat(10000).as_bytes());
    let bytes: i64 =
        s.db.query_row("SELECT SUM(length(block)) FROM search_data", [], |r| {
            r.get(0)
        })
        .unwrap();
    assert!(
        bytes < 8192,
        "one repeated search term used {bytes} index bytes"
    );
}

#[test]
fn finds_body_text_without_loading_payloads() {
    let mut s = store();
    insert(&mut s, "Generic title", b"a secret orchard phrase");
    assert_eq!(s.list("orchard", 0).unwrap().len(), 1);
}

#[test]
fn treats_search_syntax_as_literal_user_input() {
    let mut s = store();
    insert(&mut s, "Test", b"hello orchard");
    assert_eq!(s.list("orchard\" OR nonexistent*", 0).unwrap().len(), 0);
}

#[test]
fn bounds_results_and_pages_without_skipping_entries() {
    let mut s = store();
    for i in 0..125 {
        insert(&mut s, &format!("Item {i}"), format!("body {i}").as_bytes());
    }
    let first = s.list("", 0).unwrap();
    assert_eq!(first.len(), 50);
    let next = s.list("", first.last().unwrap().id).unwrap();
    assert_eq!(next.len(), 50);
    assert!(!next.iter().any(|e| first.iter().any(|f| f.id == e.id)));
}

#[test]
fn paging_reports_exact_boundaries_without_skipping_or_repeating_entries() {
    for count in [0, 49, 50, 51, 100, 101] {
        let mut s = store();
        let mut expected = (0..count)
            .map(|index| {
                insert(
                    &mut s,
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
            let page = s.list_page("", before).unwrap();
            let ids = page
                .entries
                .iter()
                .map(|entry| entry.id)
                .collect::<Vec<_>>();
            assert_eq!(ids.len(), remaining.min(50), "history count {count}");
            assert_eq!(page.has_more, remaining > 50, "history count {count}");
            assert_eq!(
                s.list("", before)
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
                    let end = s.list_page("", last.id).unwrap();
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
    let mut s = store();
    let mut expected = Vec::new();
    for index in 0..153 {
        let matches = index % 3 == 0;
        let text = if matches {
            format!("orchard marker {index}")
        } else {
            format!("other content {index}")
        };
        let id = insert(&mut s, &format!("Item {index}"), text.as_bytes());
        if matches {
            expected.push(id);
        }
    }
    expected.reverse();
    let first = s.list_page("marker orchard", 0).unwrap();
    assert_eq!(first.entries.len(), 50);
    assert!(first.has_more);
    let last = s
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
        let empty = s.list_page(query, 0).unwrap();
        assert!(empty.entries.is_empty() && !empty.has_more);
    }
}
