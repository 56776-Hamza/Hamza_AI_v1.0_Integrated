# Phase 3 — Local Knowledge Engine

## Included in this milestone
- Local file picker for PDF, DOCX, TXT and Markdown.
- PDF text extraction with Syncfusion PDF; DOCX text extraction from `word/document.xml`.
- Text chunking with overlap and source page metadata.
- SQLite document and chunk tables with cascade deletion.
- Local keyword retrieval (lexical baseline) and injection of retrieved excerpts into the local model prompt.
- Knowledge Library UI for import, list and delete.

## Retrieval status and honest limitations
This milestone uses local lexical retrieval, not vector semantic search yet. The database includes an
`embedding_json` field for the next upgrade, but embeddings are not generated in this release.
A follow-on step should add a small local embedding model and cosine-similarity retrieval. This
keeps the current release workable on an 8 GB RAM machine without keeping two models loaded at once.

## Supported document formats
- PDF: text-based PDFs. Scanned/image-only PDFs need local OCR, planned separately.
- DOCX: document body text. Headers, footers, tables and embedded images may need enhanced parsing.
- TXT and MD: UTF-8 text.

## Build
Run `flutter pub get`, then `flutter run -d windows`. On Windows, ensure the Flutter Windows desktop
workload is enabled. PDF extraction package licensing and redistribution terms must be reviewed
for the intended distribution model before publishing.

## Privacy
Files are read locally and indexed into the app's SQLite database. The current implementation
retains the original file path as metadata and stores extracted text in SQLite. It does not upload
files. If the original file is moved or deleted, its indexed text remains until the user deletes
that document entry from the Knowledge Library.
