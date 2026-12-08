use crate::{Error, Result};

/// Extracts complete paste text from bounded HTML input; display previews are limited separately.
pub fn html_plain(bytes: &[u8]) -> Result<String> {
    if bytes.len() > 256 * 1024 {
        return Err(Error::LimitExceeded(
            "HTML text extraction is limited to 256 KiB",
        ));
    }

    Ok(html2text::config::plain_no_decorate().string_from_read(bytes, 1000)?)
}

#[cfg(test)]
mod tests {
    use super::html_plain;

    #[test]
    fn html_plain_reads_content_entities_and_ignores_scripts() {
        let text = html_plain(
            b"<style>hidden</style><p><b>Orchard</b> &amp; tea &#x2615;</p><script>evil()</script>",
        )
        .unwrap();

        assert!(text.contains("Orchard & tea ☕"));
        assert!(!text.contains("evil") && !text.contains("hidden"));
    }

    #[test]
    fn html_plain_preserves_unicode_text_beyond_preview_limit() {
        let body = format!("{} END-OF-CONTENT", "mémoire 🧠 ".repeat(8000));
        let html = format!("<p>{body}</p>");
        let text = html_plain(html.as_bytes()).unwrap();

        assert_eq!(text.matches("mémoire").count(), 8000);
        assert_eq!(text.matches('🧠').count(), 8000);
        assert!(text.contains("END-OF-CONTENT"));
    }

    #[test]
    fn html_plain_rejects_input_over_extraction_limit() {
        assert!(html_plain(&vec![b'a'; 256 * 1024 + 1]).is_err());
    }
}
