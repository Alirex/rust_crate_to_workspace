/// Render a note title.
#[must_use]
pub fn render(title: &str) -> String {
    if cfg!(feature = "markdown") {
        format!("# {title}")
    } else {
        title.to_owned()
    }
}

/// Whether the export feature is on.
#[must_use]
pub const fn can_export() -> bool {
    cfg!(feature = "export")
}
