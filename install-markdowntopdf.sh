#!/bin/bash
# MarkdownToPDF Installer
# Run: bash install-markdowntopdf.sh

echo "=== MarkdownToPDF Installer ==="
echo ""

# Check macOS
if [[ "$(uname)" != "Darwin" ]]; then
    echo "ERROR: This installer only works on macOS."
    exit 1
fi

# Check for Xcode Command Line Tools (required for Homebrew)
if ! xcode-select -p &> /dev/null; then
    echo "ERROR: Xcode Command Line Tools not installed."
    echo ""
    echo "To fix, run:"
    echo "  xcode-select --install"
    echo ""
    echo "Then re-run this installer."
    exit 1
fi

# Check for Homebrew
if ! command -v brew &> /dev/null; then
    echo "Homebrew not found. Installing..."
    echo ""
    brew_script=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh) || {
        echo ""
        echo "ERROR: Failed to download Homebrew installer."
        echo ""
        echo "Possible causes:"
        echo "  - No internet connection"
        echo "  - curl not available"
        echo ""
        echo "Try installing Homebrew manually: https://brew.sh"
        exit 1
    }
    if [[ -z "$brew_script" ]]; then
        echo "ERROR: Homebrew installer script is empty."
        exit 1
    fi
    if ! /bin/bash -c "$brew_script"; then
        echo ""
        echo "ERROR: Homebrew installation failed."
        echo ""
        echo "Possible causes:"
        echo "  - Insufficient permissions"
        echo "  - Disk full"
        echo ""
        echo "Try installing Homebrew manually: https://brew.sh"
        exit 1
    fi

    # Add to path
    if [[ -f /opt/homebrew/bin/brew ]]; then
        export PATH="/opt/homebrew/bin:$PATH"
    elif [[ -f /usr/local/bin/brew ]]; then
        export PATH="/usr/local/bin:$PATH"
    fi
fi

# Verify brew is now available
if ! command -v brew &> /dev/null; then
    echo "ERROR: Homebrew installed but not in PATH."
    echo ""
    shell_rc=".zshrc"
    [[ "$SHELL" == */bash ]] && shell_rc=".bash_profile"
    if [[ -f /opt/homebrew/bin/brew ]]; then
        echo "For Apple Silicon Macs, add this to your ~/$shell_rc:"
        echo '  eval "$(/opt/homebrew/bin/brew shellenv)"'
    else
        echo "For Intel Macs, add this to your ~/$shell_rc:"
        echo '  eval "$(/usr/local/bin/brew shellenv)"'
    fi
    echo ""
    echo "Then restart your terminal and re-run this installer."
    exit 1
fi

# Install pandoc
if command -v pandoc &> /dev/null; then
    echo "pandoc already installed."
else
    echo "Installing pandoc..."
    if ! brew install pandoc; then
        echo ""
        echo "ERROR: Failed to install pandoc."
        echo ""
        echo "Possible causes:"
        echo "  - No internet connection"
        echo "  - Homebrew issues (try: brew doctor)"
        echo "  - Disk full"
        exit 1
    fi
fi

# Install weasyprint
if command -v weasyprint &> /dev/null; then
    echo "weasyprint already installed."
else
    echo "Installing weasyprint (this may take a few minutes)..."
    if ! brew install weasyprint; then
        echo ""
        echo "ERROR: Failed to install weasyprint."
        echo ""
        echo "Possible causes:"
        echo "  - No internet connection"
        echo "  - Homebrew issues (try: brew doctor)"
        echo "  - Disk full"
        echo "  - Python dependency conflicts"
        echo ""
        echo "Try running:"
        echo "  brew doctor"
        echo "  brew update"
        echo "  brew install weasyprint"
        exit 1
    fi
fi

# Verify installations
if ! command -v pandoc &> /dev/null; then
    echo "ERROR: pandoc installed but not found in PATH."
    exit 1
fi

if ! command -v weasyprint &> /dev/null; then
    echo "ERROR: weasyprint installed but not found in PATH."
    exit 1
fi

# Create app bundle
APP_DIR="$HOME/Applications/MarkdownToPDF.app"
echo "Creating $APP_DIR..."

if ! mkdir -p "$HOME/Applications"; then
    echo "ERROR: Could not create ~/Applications directory."
    exit 1
fi

# Check if app is currently running (files in bundle are open)
if [[ -d "$APP_DIR" ]]; then
    lsof_result=$(lsof +D "$APP_DIR" 2>&1) && {
        echo "ERROR: MarkdownToPDF is currently running."
        echo "Please close it and re-run this installer."
        exit 1
    }
    # lsof failed (no files open) - safe to proceed
fi

# Create AppleScript droplet
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

cat > "$TEMP_DIR/md2pdf.applescript" << 'APPLESCRIPT'
on open theFiles
    set shellScript to (POSIX path of (path to me)) & "Contents/Resources/convert.sh"
    repeat with theFile in theFiles
        set filePath to POSIX path of theFile
        do shell script quoted form of shellScript & " " & quoted form of filePath
    end repeat
end open

on run
    display dialog "Drop .md files onto this app to convert to PDF." buttons {"OK"} default button "OK"
end run
APPLESCRIPT

if ! osacompile -o "$TEMP_DIR/MarkdownToPDF.app" "$TEMP_DIR/md2pdf.applescript"; then
    echo "ERROR: Failed to compile AppleScript app."
    exit 1
fi

TEMP_APP="$TEMP_DIR/MarkdownToPDF.app"

# Create the conversion script
mkdir -p "$TEMP_APP/Contents/Resources"
cat > "$TEMP_APP/Contents/Resources/convert.sh" << 'SCRIPT'
#!/bin/bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

css_path="$(dirname "$0")/md2pdf.css"
err_log=$(mktemp "${TMPDIR:-/tmp}/md2pdf_err.XXXXXX") || exit 1
trap 'rm -f "$err_log"' EXIT

for f in "$@"; do
    out="${f%.*}.pdf"
    resource_path=$(dirname "$f")
    if pandoc "$f" -o "$out" --pdf-engine=weasyprint --css="$css_path" --resource-path="$resource_path" -f markdown+gfm_auto_identifiers 2>"$err_log"; then
        open -a Preview "$out"
    else
        errmsg=$(head -c 500 "$err_log" | tr -d '\000-\011\013-\037')
        osascript - "$errmsg" << 'ERROR_DIALOG'
on run argv
    display dialog ("PDF conversion failed: " & item 1 of argv) buttons {"OK"} with icon stop
end run
ERROR_DIALOG
    fi
done
SCRIPT
chmod +x "$TEMP_APP/Contents/Resources/convert.sh"

# Create CSS file
cat > "$TEMP_APP/Contents/Resources/md2pdf.css" << 'CSSEOF'
body { font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; font-size: 8pt; line-height: 1.5; }
h1, h2, h3, h4, h5, h6 { margin-top: 1.2em; margin-bottom: 0.5em; font-weight: 600; }
h1 { font-size: 16pt; } h2 { font-size: 13pt; } h3 { font-size: 11pt; }
h4, h5, h6 { font-size: 9pt; }
code, pre { font-family: "SF Mono", Menlo, monospace; font-size: 7pt; }
pre { background: #f5f5f5; padding: 8px; border-radius: 4px; }
code { background: #f0f0f0; padding: 1px 4px; border-radius: 2px; }
pre code { background: none; padding: 0; }
a { color: #0066cc; text-decoration: underline; }
blockquote { margin: 1em 0; padding-left: 1em; border-left: 3px solid #ccc; color: #555; }
table { border-collapse: collapse; margin: 1em 0; }
th, td { border: 1px solid #ddd; padding: 6px 10px; text-align: left; }
th { background: #f5f5f5; font-weight: 600; }
ul, ol { margin: 0.5em 0; padding-left: 1.5em; }
hr { border: none; border-top: 1px solid #ddd; margin: 1.5em 0; }
img { max-width: 100%; height: auto; }
CSSEOF

# Add document types to Info.plist
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes array" "$TEMP_APP/Contents/Info.plist" 2>/dev/null
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0 dict" "$TEMP_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions array" "$TEMP_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions:0 string md" "$TEMP_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions:1 string markdown" "$TEMP_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions:2 string mdown" "$TEMP_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeName string Markdown" "$TEMP_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeRole string Viewer" "$TEMP_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:LSHandlerRank string Default" "$TEMP_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.local.markdowntopdf" "$TEMP_APP/Contents/Info.plist" 2>/dev/null || \
    /usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.local.markdowntopdf" "$TEMP_APP/Contents/Info.plist"

# Verify temp app was created correctly
if [[ ! -f "$TEMP_APP/Contents/Info.plist" ]] || [[ ! -f "$TEMP_APP/Contents/Resources/convert.sh" ]] || [[ ! -f "$TEMP_APP/Contents/Resources/md2pdf.css" ]]; then
    echo "ERROR: Failed to create app bundle files."
    exit 1
fi

# Sign the app
if ! codesign --force --deep --sign - "$TEMP_APP"; then
    echo "ERROR: Failed to sign app bundle."
    exit 1
fi

# Stage the new app on the destination filesystem before replacing the old app
INSTALL_STAGE_DIR=$(mktemp -d "$HOME/Applications/.MarkdownToPDF.install.XXXXXX") || {
    echo "ERROR: Could not create installation staging directory."
    exit 1
}
STAGED_APP="$INSTALL_STAGE_DIR/MarkdownToPDF.app"
if ! mv "$TEMP_APP" "$STAGED_APP"; then
    echo "ERROR: Failed to stage app bundle."
    rm -rf "$INSTALL_STAGE_DIR"
    exit 1
fi

BACKUP_APP="$INSTALL_STAGE_DIR/Previous-MarkdownToPDF.app"
if [[ -d "$APP_DIR" ]] && ! mv "$APP_DIR" "$BACKUP_APP"; then
    echo "ERROR: Failed to preserve existing app bundle."
    rm -rf "$INSTALL_STAGE_DIR"
    exit 1
fi

if ! mv "$STAGED_APP" "$APP_DIR"; then
    echo "ERROR: Failed to install app bundle."
    if [[ -d "$BACKUP_APP" ]]; then
        rm -rf "$APP_DIR"
        if ! mv "$BACKUP_APP" "$APP_DIR"; then
            echo "ERROR: Failed to restore previous app bundle from: $BACKUP_APP"
            exit 1
        fi
    fi
    rm -rf "$INSTALL_STAGE_DIR"
    exit 1
fi
rm -rf "$INSTALL_STAGE_DIR"

# Register with Launch Services
if ! /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DIR"; then
    echo "WARNING: Could not register app with Launch Services."
    echo "The app should still work, but you may need to set it as default manually."
fi

# Install duti if needed (for setting default file associations)
if ! command -v duti &> /dev/null; then
    echo "Installing duti..."
    if ! brew install duti; then
        echo "WARNING: Could not install duti. You may need to set default app manually."
    fi
fi

# Set as default handler for markdown files
if command -v duti &> /dev/null; then
    echo "Setting MarkdownToPDF as default for .md files..."
    duti -s com.local.markdowntopdf .md all
    duti -s com.local.markdowntopdf .markdown all
    duti -s com.local.markdowntopdf .mdown all
fi

echo ""
echo "=== Installation Complete ==="
echo ""
echo "MarkdownToPDF installed to: $APP_DIR"
echo ""
echo "Double-click any .md file to convert and view as PDF."
echo ""
echo "If .md files don't open with MarkdownToPDF automatically:"
echo "  1. Right-click any .md file in Finder"
echo "  2. Select 'Get Info'"
echo "  3. Under 'Open with:', choose 'MarkdownToPDF'"
echo "  4. Click 'Change All...'"
