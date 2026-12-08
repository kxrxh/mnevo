use crate::{Error, Result};

pub fn html_plain(bytes: &[u8]) -> Result<String> {
    if bytes.len() > 256 * 1024 {
        return Err(Error::LimitExceeded(
            "HTML text extraction is limited to 256 KiB",
        ));
    }
    let text = html2text::config::plain_no_decorate().string_from_read(bytes, 1000)?;
    let mut end = text.len().min(64 * 1024);
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    Ok(text[..end].to_owned())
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
