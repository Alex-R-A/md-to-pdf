# MarkdownToPDF

A macOS installer that creates a native app for converting Markdown files to PDF. Double-click any `.md` file to convert and view it in Preview.

## Requirements

- macOS (Apple Silicon or Intel)
- Xcode Command Line Tools

## Installation

```bash
bash install-markdowntopdf.sh
```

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

Double-click any `.md`, `.markdown`, or `.mdown` file. The PDF is created in the same directory and opens in Preview.

## Uninstall

Remove the app and its dependencies manually:
```bash
rm -rf ~/Applications/MarkdownToPDF.app
brew uninstall weasyprint pandoc  # optional
```

## Design Decisions

The following behaviors are intentional:

- **No uninstall command**: Removal is straightforward enough to not warrant a dedicated uninstaller.
- **Silent stderr on success**: Successful conversions suppress warnings to avoid noisy output. Errors are shown in a dialog on failure.
- **Hardcoded font sizes** (8pt body, 7pt code): Dynamic sizing produced inconsistent results across documents.
- **PDF overwrite without warning**: The workflow prioritizes speed. The source `.md` file is never modified.

## Customization

Edit the CSS at `~/Applications/MarkdownToPDF.app/Contents/Resources/md2pdf.css` to change styling.
