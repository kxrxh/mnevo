use rusqlite::Connection;
use std::{error::Error, fs, path::Path};

fn run(db: &Connection, path: &Path) -> Result<(), Box<dyn Error>> {
    db.execute_batch(&fs::read_to_string(path)?)
        .map_err(|error| format!("{}: {error}", path.display()))?;
    Ok(())
}

fn check_queries(db: &Connection, directory: &Path) -> Result<(), Box<dyn Error>> {
    let mut paths = fs::read_dir(directory)?
        .map(|entry| entry.map(|entry| entry.path()))
        .collect::<Result<Vec<_>, _>>()?;
    paths.sort();
    for path in paths {
        if path.is_dir() {
            check_queries(db, &path)?;
        } else if path.extension().is_some_and(|extension| extension == "sql") {
            db.prepare(&fs::read_to_string(&path)?)
                .map_err(|error| format!("{}: {error}", path.display()))?;
        }
    }
    Ok(())
}

fn main() -> Result<(), Box<dyn Error>> {
    println!("cargo:rerun-if-changed=sql");
    println!("cargo:rerun-if-changed=tests/fixtures/legacy_previews.sql");

    // Use the bundled SQLite version, never a developer's history database.
    let db = Connection::open_in_memory()?;
    run(&db, Path::new("sql/schema.sql"))?;
    check_queries(&db, Path::new("sql/queries"))?;
    run(&db, Path::new("sql/scripts/capture/begin.sql"))?;
    run(&db, Path::new("sql/scripts/capture/abort.sql"))?;
    run(&db, Path::new("sql/scripts/capture/begin.sql"))?;
    run(&db, Path::new("sql/scripts/capture/commit.sql"))?;
    run(&db, Path::new("sql/scripts/maintenance/vacuum.sql"))?;
    run(&db, Path::new("sql/migrations/compact_search.sql"))?;
    check_queries(&db, Path::new("sql/queries"))?;

    let legacy = Connection::open_in_memory()?;
    run(&legacy, Path::new("tests/fixtures/legacy_previews.sql"))?;
    run(&legacy, Path::new("sql/migrations/preview_codec.sql"))?;
    run(&legacy, Path::new("sql/schema.sql"))?;
    check_queries(&legacy, Path::new("sql/queries"))?;
    Ok(())
}
