//! Checks embedded SQL against fresh and migrated in-memory schemas during every build.

use rusqlite::Connection;
use std::{error::Error, fs, path::Path};

fn main() -> Result<(), Box<dyn Error>> {
    println!("cargo:rerun-if-changed=sql");
    println!("cargo:rerun-if-changed=tests/fixtures/legacy_previews.sql");
    println!("cargo:rerun-if-changed=tests/fixtures/legacy_history.sql");

    // Use the bundled SQLite version, never a developer's history database.
    let database = Connection::open_in_memory()?;
    execute_script(&database, Path::new("sql/schema.sql"))?;
    execute_script(&database, Path::new("sql/scripts/schema/pin_order.sql"))?;
    validate_queries(&database, Path::new("sql/queries"))?;

    execute_script(&database, Path::new("sql/scripts/capture/begin.sql"))?;
    execute_script(&database, Path::new("sql/scripts/capture/abort.sql"))?;
    execute_script(&database, Path::new("sql/scripts/capture/begin.sql"))?;
    execute_script(&database, Path::new("sql/scripts/capture/commit.sql"))?;

    execute_script(&database, Path::new("sql/scripts/maintenance/vacuum.sql"))?;
    execute_script(&database, Path::new("sql/migrations/compact_search.sql"))?;
    validate_queries(&database, Path::new("sql/queries"))?;

    let legacy_database = Connection::open_in_memory()?;
    execute_script(
        &legacy_database,
        Path::new("tests/fixtures/legacy_previews.sql"),
    )?;
    execute_script(
        &legacy_database,
        Path::new("sql/migrations/preview_codec.sql"),
    )?;
    execute_script(
        &legacy_database,
        Path::new("tests/fixtures/legacy_history.sql"),
    )?;
    execute_script(&legacy_database, Path::new("sql/schema.sql"))?;
    execute_script(&legacy_database, Path::new("sql/migrations/pin_column.sql"))?;
    execute_script(
        &legacy_database,
        Path::new("sql/migrations/custom_title_column.sql"),
    )?;
    execute_script(
        &legacy_database,
        Path::new("sql/scripts/schema/pin_order.sql"),
    )?;
    validate_queries(&legacy_database, Path::new("sql/queries"))?;
    Ok(())
}

fn execute_script(database: &Connection, path: &Path) -> Result<(), Box<dyn Error>> {
    database
        .execute_batch(&fs::read_to_string(path)?)
        .map_err(|error| format!("{}: {error}", path.display()))?;
    Ok(())
}

fn validate_queries(database: &Connection, directory: &Path) -> Result<(), Box<dyn Error>> {
    let mut paths = fs::read_dir(directory)?
        .map(|entry| entry.map(|entry| entry.path()))
        .collect::<Result<Vec<_>, _>>()?;
    paths.sort();

    for path in paths {
        if path.is_dir() {
            validate_queries(database, &path)?;
        } else if path.extension().is_some_and(|extension| extension == "sql") {
            database
                .prepare(&fs::read_to_string(&path)?)
                .map_err(|error| format!("{}: {error}", path.display()))?;
        }
    }
    Ok(())
}
