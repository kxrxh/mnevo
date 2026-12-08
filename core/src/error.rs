/// Storage and bridge failures, with database operations retaining their SQLite cause.
#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{operation}: {source}")]
    Database {
        operation: &'static str,
        #[source]
        source: rusqlite::Error,
    },

    #[error("{0}")]
    InvalidInput(&'static str),
    #[error("{0}")]
    InvalidState(&'static str),
    #[error("{0}")]
    LimitExceeded(&'static str),
    #[error("{0}")]
    InvalidData(&'static str),
    #[error("database is in use; try again after other readers close")]
    DatabaseBusy,

    #[error(transparent)]
    Io(#[from] std::io::Error),
    #[error(transparent)]
    Json(#[from] serde_json::Error),
    #[error(transparent)]
    Utf8(#[from] std::str::Utf8Error),
    #[error(transparent)]
    Nul(#[from] std::ffi::NulError),
    #[error(transparent)]
    Html(#[from] html2text::Error),
}

impl Error {
    pub fn database(operation: &'static str, source: rusqlite::Error) -> Self {
        Self::Database { operation, source }
    }
}

impl From<rusqlite::Error> for Error {
    fn from(source: rusqlite::Error) -> Self {
        Self::database("database operation", source)
    }
}

#[cfg(test)]
mod tests {
    use super::Error;
    use std::error::Error as _;

    #[test]
    fn database_error_keeps_operation_and_source() {
        let error = Error::database("history/list.sql", rusqlite::Error::InvalidQuery);

        assert_eq!(
            error.to_string(),
            "history/list.sql: Query is not read-only"
        );
        assert!(matches!(
            error,
            Error::Database {
                operation: "history/list.sql",
                ..
            }
        ));
        assert!(error.source().unwrap().is::<rusqlite::Error>());
    }

    #[test]
    fn validation_error_is_distinct_from_database_failure() {
        let error = Error::InvalidInput("unknown operation");

        assert_eq!(error.to_string(), "unknown operation");
        assert!(matches!(error, Error::InvalidInput(_)));
        assert!(error.source().is_none());
    }
}
