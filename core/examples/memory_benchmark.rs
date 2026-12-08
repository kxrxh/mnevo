// Run save and read as separate release processes under /usr/bin/time -l.
// Usage: memory_benchmark save|read DATABASE random|repeat KIND [BYTES]
use std::{fs::OpenOptions, path::Path, time::Instant};

use mnevo_core::{Store, MAX_REPRESENTATION};
use rusqlite::{Connection, OpenFlags};

const TITLE: &str = "Mnevo large-payload memory benchmark";
const SEED: u64 = 0x4d6e_6576_6f20_2026;
const REPEAT: &[u8] = b"Clipboard text: project notes, code snippets and daily tasks.\n";
const USAGE: &str = "usage: memory_benchmark save|read DATABASE random|repeat KIND [BYTES]";

fn fill(bytes: &mut [u8], pattern: &str, offset: usize, state: &mut u64) {
    if pattern == "repeat" {
        for (index, byte) in bytes.iter_mut().enumerate() {
            *byte = REPEAT[(offset + index) % REPEAT.len()];
        }
    } else {
        for chunk in bytes.chunks_mut(8) {
            *state ^= *state << 13;
            *state ^= *state >> 7;
            *state ^= *state << 17;
            chunk.copy_from_slice(&state.to_le_bytes()[..chunk.len()]);
        }
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = std::env::args().collect();
    if !(5..=6).contains(&args.len()) {
        return Err(USAGE.into());
    }
    let operation = args[1].as_str();
    let path = Path::new(&args[2]);
    let pattern = args[3].as_str();
    let kind = args[4].as_str();
    let size = args
        .get(5)
        .map(|value| value.parse::<usize>())
        .transpose()?
        .unwrap_or(MAX_REPRESENTATION);
    if !matches!(operation, "save" | "read") || !matches!(pattern, "random" | "repeat") {
        return Err(USAGE.into());
    }
    if !(1..=MAX_REPRESENTATION).contains(&size) || kind.is_empty() || kind.len() > 256 {
        return Err(
            "use 1 byte through 64 MiB of data and a nonempty format kind of at most 256 bytes"
                .into(),
        );
    }

    if operation == "save" {
        // create_new prevents an accidental run from replacing an existing history database.
        drop(OpenOptions::new().write(true).create_new(true).open(path)?);
        let mut bytes = vec![0; size];
        let mut state = SEED;
        fill(&mut bytes, pattern, 0, &mut state);
        let mut store = Store::open(path)?;
        let start = Instant::now();
        store.begin(TITLE, "Benchmark")?;
        store.add(0, kind, &bytes)?;
        let id = store.commit()?;
        store.checkpoint()?;
        println!(
            "operation=save pattern={pattern} kind={kind} bytes={size} id={id} elapsed_ms={:.3} validation=deferred_to_read",
            start.elapsed().as_secs_f64() * 1000.0
        );
        drop(bytes);
        println!("stats={}", store.stats()?);
    } else {
        // Validate the fixture read-only before Store::open can run schema migrations.
        let check = Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_ONLY)?;
        let (count, title): (i64, Option<String>) =
            check.query_row("SELECT COUNT(*), MIN(title) FROM clips", [], |row| {
                Ok((row.get(0)?, row.get(1)?))
            })?;
        if count != 1 || title.as_deref() != Some(TITLE) {
            return Err("read requires a database created by this benchmark's save command".into());
        }
        drop(check);
        let store = Store::open(path)?;
        let entry = store
            .list("", 0)?
            .into_iter()
            .next()
            .ok_or("missing benchmark item")?;
        let representations = store.representations(entry.id)?;
        if representations.len() != 1
            || representations[0].item != 0
            || representations[0].kind != kind
        {
            return Err("benchmark format kind does not match the saved item".into());
        }
        let start = Instant::now();
        let bytes = store.read(entry.id, 0, kind)?;
        let elapsed = start.elapsed();
        if bytes.len() != size {
            return Err("restored byte count does not match BYTES".into());
        }
        let mut expected = [0; 8192];
        let mut state = SEED;
        for (index, actual) in bytes.chunks(expected.len()).enumerate() {
            let expected = &mut expected[..actual.len()];
            fill(expected, pattern, index * 8192, &mut state);
            if actual != expected {
                return Err("restored bytes do not match the deterministic fixture".into());
            }
        }
        println!(
            "operation=read pattern={pattern} kind={kind} bytes={size} id={} elapsed_ms={:.3} validation=ok",
            entry.id,
            elapsed.as_secs_f64() * 1000.0
        );
        println!("stats={}", store.stats()?);
    }
    Ok(())
}
