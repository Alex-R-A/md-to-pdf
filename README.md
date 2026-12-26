# MarkdownToPDF

A macOS installer that creates a native app for converting Markdown files to PDF. Double-click any `.md` file to convert and view it in Preview.

## Requirements

- macOS 15 or later on Apple Silicon. Intel Macs may work, but Homebrew no longer builds pandoc and weasyprint for them, so installing those can be very slow or fail.
- Xcode Command Line Tools when Homebrew, pandoc, or weasyprint must be installed
- pandoc 3.8 and weasyprint 68.1 or later, if they are already installed

## Installation

```bash
git clone https://github.com/Alex-R-A/md-to-pdf.git
cd md-to-pdf
bash install-markdowntopdf.sh
```

The cloned folder is not needed after installation. To update the app, pull the latest version and run the installer again.

The installer will:
1. Install Homebrew (if not present)
2. Install pandoc, weasyprint, and duti via Homebrew
3. Create `~/Applications/MarkdownToPDF.app`
4. Set MarkdownToPDF as the default handler for `.md`, `.markdown`, and `.mdown` files

If automatic file association fails, set manually:
1. Right-click any `.md` file in Finder
2. Select "Get Info"
3. Under "Open with:", choose "MarkdownToPDF"
4. Click "Change All..."

## Usage

Double-click any `.md`, `.markdown`, or `.mdown` file, or drop files onto the app. The PDF is created in the same directory and opens in Preview.

## What Ends Up in the PDF

- **Web images** are downloaded while converting, so opening a Markdown file contacts the servers its images point to. A server that does not respond delays the PDF by about 30 seconds per image.
- **Local images** must be in the Markdown file's folder or below it. Absolute paths and `../` are not read.
- **Images that cannot be included** are replaced by visible text such as `[Image not included: images/logo.png]`.
- **HTML comments** are hidden. Common formatting tags such as `<br>`, `<kbd>`, `<details>`, and `<img>` work. Scripts, styles, iframes, and media tags are removed.
- **Relative links** point to the files on this Mac, so they contain the full local path, including your user name. Keep this in mind when sharing the PDF.

## Tests

Run these after changing the installer. They check the converter without installing anything or opening windows, and need poppler in addition to the installed tools:

```bash
brew install poppler
bash tests/test-converter.sh
```

## Uninstall

Remove the app manually. Remove customization and Homebrew packages only if they are no longer needed elsewhere:
```bash
rm -rf "$HOME/Applications/MarkdownToPDF.app"
rm -f "$HOME/Applications/.MarkdownToPDF.install.lock"
rm -rf "$HOME/Library/Application Support/MarkdownToPDF"  # optional
brew uninstall weasyprint pandoc duti  # optional
```

## Design Decisions

The following behaviors are intentional:

- **No uninstall command**: Removal is straightforward enough to not warrant a dedicated uninstaller.
- **Silent stderr on success**: Successful conversions suppress warnings to avoid noisy output. Errors are shown in a dialog on failure.
- **Hardcoded font sizes** (8pt body, 7pt code): Dynamic sizing produced inconsistent results across documents.
- **PDF overwrite without warning**: The workflow prioritizes speed. The source file is never modified, and an existing PDF is kept if the conversion fails.
- **No document stylesheets**: A `css` entry in a document's metadata stops the conversion. Use the customization below instead.

## Customization

Copy the default stylesheet to Application Support, then edit that copy:

```bash
mkdir -p "$HOME/Library/Application Support/MarkdownToPDF"
cp -n "$HOME/Applications/MarkdownToPDF.app/Contents/Resources/md2pdf.css" \
  "$HOME/Library/Application Support/MarkdownToPDF/md2pdf.css"
```

The external stylesheet replaces the bundled default and survives app reinstalls without invalidating the app signature. CSS `url(...)` resources are blocked, and using one stops the conversion.

Pages are A4 by default. For US Letter, add this to the stylesheet:

```css
@page { size: Letter; }
```
