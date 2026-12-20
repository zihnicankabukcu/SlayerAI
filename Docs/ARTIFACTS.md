# Export and revision
- Per-message overflow menu and conversation toolbar: Markdown, TXT, plain-text paginated PDF. Full conversation export includes message text, date, role and attachment names, not a binary archive.
- create_artifact generates real files in conversation workspace (iCloud when connected). revise_artifact uses a scoped source UUID, UTF-8 content, append/replace and a distinct same-extension filename. Originals are retained. Append is exact; supply separators.
- File detail shows a limited preview and shares original bytes via iOS ShareLink. For text files in conversation files, edit and save a named copy. Imported Office documents are not overwritten or converted back to native format.
- Boundaries: text output up to 1 MB; rendered PDF up to 400 pages. No native Numbers/Pages/Word editing, no full-fidelity Markdown PDF rendering. Exported share copies are temporary device files; iOS controls the destination.
