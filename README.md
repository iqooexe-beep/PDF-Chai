# PDF Chai? — Flutter Android App

A polished Material 3 document-discovery app with light, dark and system themes.

## Multi-catalogue search
Searches these public catalogues in parallel:
- Internet Archive (PDF records and metadata-based PDF resolution)
- Open Library (book discovery; availability depends on the record)
- Google Books (book discovery and downloadable PDFs where exposed)
- arXiv (research papers and PDF links)
- Europe PMC (including PubMed Central records where available)
- DOAJ (open-access journal articles)
- Crossref (scholarly metadata and publisher links)
- Zenodo (research outputs and PDF files where exposed)
- Semantic Scholar (research papers and open-access PDF links)

Each provider is queried independently. A temporary outage or rate limit at one source does not prevent results from the others. Results show their source, and source links open the original record. Some catalogues provide metadata rather than a direct PDF; those results open the original source instead of claiming a PDF is downloadable.

## Features
- Parallel multi-source search with duplicate reduction.
- In-app PDF preview when a direct PDF URL is available.
- Original source links and source labels.
- Saved/favourite records stored locally.
- Light, dark and system appearance modes.
- GitHub Actions workflow builds a release APK without a local PC.

## Build using GitHub (phone-only workflow)
1. Create a GitHub repository and upload the extracted project contents.
2. Keep the `.github` folder and its workflow file.
3. Open the repository's **Actions** tab.
4. Select **Build PDF Chai APK** and tap **Run workflow** (or push to `main`).
5. Download the `pdf-chai-release-apk` artifact from the completed run.
6. Extract the artifact ZIP and install `app-release.apk` on your Android phone.

## Search coverage and rights
PDF Chai? searches the catalogues listed above; it does not search every website or every PDF on the internet. Search coverage, metadata, rate limits, PDF availability and access rights depend on each provider and the original publisher. Some providers (for example CORE) require an API key and are not enabled in this key-free build. Always follow the source's copyright and access terms.

## Project structure
- `lib/main.dart` — UI, themes, provider adapters, search and saved shelf
- `.github/workflows/build-apk.yml` — cloud APK build
