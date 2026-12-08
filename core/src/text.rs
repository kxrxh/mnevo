use crate::{Error, Result};

/// Extracts a bounded UTF-8 preview while leaving the original HTML untouched.
pub fn html_plain(bytes: &[u8]) -> Result<String> {
    if bytes.len() > 256 * 1024 {
        return Err(Error::LimitExceeded(
            "HTML text extraction is limited to 256 KiB",
        ));
    }

    let plain_text = html2text::config::plain_no_decorate().string_from_read(bytes, 1000)?;

    let mut preview_end = plain_text.len().min(64 * 1024);
    while !plain_text.is_char_boundary(preview_end) {
        preview_end -= 1;
    }
    Ok(plain_text[..preview_end].to_owned())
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
}
