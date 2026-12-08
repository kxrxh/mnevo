use mnevo_core::Store;
use std::{path::Path, time::Instant};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().collect();
    let path = args.get(1).ok_or("usage: benchmark DATABASE [COUNT]")?;
    let count: usize = args
        .get(2)
        .map(|s| s.parse())
        .transpose()?
        .unwrap_or(100_000);
    let mut s = Store::open(Path::new(path))?;
    if count > 0 {
        let start = Instant::now();
        for i in 0..count {
            let text=format!("Entry {i}. {}", "Clipboard text: project notes, code snippets, daily tasks and orchard reminders.\n".repeat(200));
            s.begin(&format!("Entry {i}"), "Text")?;
            s.add(0, "public.utf8-plain-text", text.as_bytes())?;
            s.set_preview(
                "text",
                "Synthetic fixture",
                text.as_bytes()
                    .get(..text.len().min(64 * 1024))
                    .ok_or("invalid fixture length")?,
            )?;
            s.commit()?;
        }
        s.checkpoint()?;
        println!(
            "insert_count={count} insert_seconds={:.3}",
            start.elapsed().as_secs_f64()
        );
    }
    println!("stats={}", s.stats()?);
    for query in ["", "orchard", "Entry 12345", "nonexistentquery"] {
        let mut times = Vec::new();
        for _ in 0..20 {
            let start = Instant::now();
            let rows = s.list(query, 0)?;
            std::hint::black_box(rows);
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
