//! Seeds synthetic text history, then measures metadata search without loading payloads.

use mnevo_core::Store;
use std::{path::Path, time::Instant};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn main() -> Result<()> {
    let arguments: Vec<_> = std::env::args().collect();
    let path = arguments
        .get(1)
        .ok_or("usage: benchmark DATABASE [COUNT]")?;
    let count: usize = arguments
        .get(2)
        .map(|value| value.parse())
        .transpose()?
        .unwrap_or(100_000);

    let mut store = Store::open(Path::new(path))?;
    if count > 0 {
        seed_history(&mut store, count)?;
    }
    println!("stats={}", store.stats()?);
    measure_queries(&store)
}

fn seed_history(store: &mut Store, count: usize) -> Result<()> {
    let start = Instant::now();
    for index in 0..count {
        let text = format!(
            "Entry {index}. {}",
            "Clipboard text: project notes, code snippets, daily tasks and orchard reminders.\n"
                .repeat(200)
        );
        store.begin(&format!("Entry {index}"), "Text")?;
        store.add(0, "public.utf8-plain-text", text.as_bytes())?;
        store.set_preview(
            "text",
            "Synthetic fixture",
            text.as_bytes()
                .get(..text.len().min(64 * 1024))
                .ok_or("invalid fixture length")?,
        )?;
        store.commit()?;
    }
    store.checkpoint()?;

    println!(
        "insert_count={count} insert_seconds={:.3}",
        start.elapsed().as_secs_f64()
    );
    Ok(())
}

fn measure_queries(store: &Store) -> Result<()> {
    for query in ["", "orchard", "Entry 12345", "nonexistentquery"] {
        let mut times = Vec::new();
        for _ in 0..20 {
            let start = Instant::now();
            let entries = store.list(query, 0)?;
            std::hint::black_box(entries);
            times.push(start.elapsed().as_secs_f64() * 1000.);
        }
        times.sort_by(f64::total_cmp);

        println!(
            "query={query:?} median_ms={:.3} max_ms={:.3}",
            times[10], times[19]
        );
    }
    Ok(())
}
