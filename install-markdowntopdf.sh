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

# Add an existing standard Homebrew installation to PATH
if ! command -v brew &> /dev/null; then
    if [[ -x /opt/homebrew/bin/brew ]]; then
        export PATH="/opt/homebrew/bin:$PATH"
    elif [[ -x /usr/local/bin/brew ]]; then
        export PATH="/usr/local/bin:$PATH"
    fi
fi

# Xcode Command Line Tools are needed only when required packages must be installed
if { ! command -v brew &> /dev/null || ! command -v pandoc &> /dev/null || ! command -v weasyprint &> /dev/null; } &&
   ! xcode-select -p &> /dev/null; then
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

if [[ "$(weasyprint --help 2>&1)" != *"--allowed-protocols"* ]]; then
    echo "ERROR: Installed weasyprint does not support restricted resource protocols."
    echo "Upgrade it with: brew upgrade weasyprint"
    exit 1
fi

# Create app bundle
APP_DIR="$HOME/Applications/MarkdownToPDF.app"
echo "Creating $APP_DIR..."

if ! mkdir -p "$HOME/Applications"; then
    echo "ERROR: Could not create ~/Applications directory."
    exit 1
fi

# Check if the app executable is currently running
if [[ -d "$APP_DIR" ]]; then
    app_executable="$APP_DIR/Contents/MacOS/applet"
    if ! process_list=$(ps -axww -o command=); then
        echo "ERROR: Could not inspect running processes."
        exit 1
    fi
    while IFS= read -r process_command; do
        case "$process_command" in
            "$app_executable"|"$app_executable "*)
                echo "ERROR: MarkdownToPDF is currently running."
                echo "Please close it and re-run this installer."
                exit 1
                ;;
        esac
    done <<< "$process_list"
fi

# Create AppleScript droplet
if ! TEMP_DIR=$(mktemp -d); then
    echo "ERROR: Could not create temporary build directory."
    exit 1
fi
INSTALL_STAGE_DIR=""
BACKUP_APP=""
INSTALL_COMPLETE=false

cleanup_install() {
    if [[ -n "$BACKUP_APP" ]] && [[ -d "$BACKUP_APP" ]] && [[ "$INSTALL_COMPLETE" != true ]]; then
        rm -rf "$APP_DIR"
        if ! mv "$BACKUP_APP" "$APP_DIR"; then
            echo "ERROR: Failed to restore previous app bundle from: $BACKUP_APP" >&2
            rm -rf "$TEMP_DIR"
            return
        fi
    fi
    [[ -n "$INSTALL_STAGE_DIR" ]] && rm -rf "$INSTALL_STAGE_DIR"
    rm -rf "$TEMP_DIR"
}
trap cleanup_install EXIT
trap 'exit 1' HUP INT TERM

cat > "$TEMP_DIR/md2pdf.applescript" << 'APPLESCRIPT'
on open theFiles
    set shellScript to (POSIX path of (path to me)) & "Contents/Resources/convert.sh"
    set shellCommand to quoted form of shellScript
    repeat with theFile in theFiles
        set filePath to POSIX path of theFile
        set shellCommand to shellCommand & " " & quoted form of filePath
    end repeat
    with timeout of 3600 seconds
        do shell script shellCommand
    end timeout
end open

on run
    display dialog "Drop .md files onto this app to convert to PDF." buttons {"OK"} default button "OK"
end run
APPLESCRIPT
if [[ $? -ne 0 ]]; then
    echo "ERROR: Failed to write AppleScript source."
    exit 1
fi

if ! osacompile -o "$TEMP_DIR/MarkdownToPDF.app" "$TEMP_DIR/md2pdf.applescript"; then
    echo "ERROR: Failed to compile AppleScript app."
    exit 1
fi

TEMP_APP="$TEMP_DIR/MarkdownToPDF.app"

# Create the conversion script
if ! mkdir -p "$TEMP_APP/Contents/Resources"; then
    echo "ERROR: Failed to create app resource directory."
    exit 1
fi
cat > "$TEMP_APP/Contents/Resources/convert.sh" << 'SCRIPT'
#!/bin/bash
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

css_path="$(dirname "$0")/md2pdf.css"
custom_css_path="$HOME/Library/Application Support/MarkdownToPDF/md2pdf.css"
[[ -f "$custom_css_path" ]] && css_path="$custom_css_path"
filter_path="$(dirname "$0")/safe-resources.lua"
err_log=$(mktemp "${TMPDIR:-/tmp}/md2pdf_err.XXXXXX") || exit 1
temp_output_dir=""

cleanup_conversion() {
    rm -f "$err_log"
    [[ -n "$temp_output_dir" ]] && rm -rf "$temp_output_dir"
}
trap cleanup_conversion EXIT

generated_outputs=()

output_already_used() {
    local candidate="$1"
    local generated_output
    for generated_output in "${generated_outputs[@]}"; do
        [[ "$generated_output" == "$candidate" ]] && return 0
    done
    return 1
}

show_dialog() {
    osascript - "$1" << 'MESSAGE_DIALOG'
on run argv
    display dialog (item 1 of argv) buttons {"OK"} with icon stop
end run
MESSAGE_DIALOG
}

for f in "$@"; do
    out="${f%.*}.pdf"
    if output_already_used "$out"; then
        out="${f}.pdf"
        suffix=2
        while output_already_used "$out"; do
            out="${f}.${suffix}.pdf"
            suffix=$((suffix + 1))
        done
    fi
    generated_outputs+=("$out")
    resource_path=$(dirname "$f")
    if ! temp_output_dir=$(mktemp -d "${out}.tmp.XXXXXX"); then
        errmsg="Could not create temporary PDF beside the output file."
    elif pandoc "$f" -o "$temp_output_dir/output.pdf" --pdf-engine=weasyprint --pdf-engine-opt=--allowed-protocols=file,data --css="$css_path" --lua-filter="$filter_path" --resource-path="$resource_path" -f markdown+gfm_auto_identifiers-raw_html-raw_attribute 2>"$err_log"; then
        if grep -q '^[[:space:]]*ERROR:' "$err_log"; then
            errmsg=$(head -c 500 "$err_log" | tr -d '\000-\011\013-\037')
        elif mv -f "$temp_output_dir/output.pdf" "$out"; then
            rm -rf "$temp_output_dir"
            temp_output_dir=""
            if ! open -a Preview "$out"; then
                show_dialog "PDF created at $out, but Preview could not be opened."
            fi
            continue
        else
            errmsg="Could not replace the output PDF."
        fi
    else
        errmsg=$(head -c 500 "$err_log" | tr -d '\000-\011\013-\037')
        [[ -z "$errmsg" ]] && errmsg="Pandoc exited without an error message."
    fi
    [[ -n "$temp_output_dir" ]] && rm -rf "$temp_output_dir"
    temp_output_dir=""
    show_dialog "PDF conversion failed: $errmsg"
done
SCRIPT
if [[ $? -ne 0 ]]; then
    echo "ERROR: Failed to write conversion script."
    exit 1
fi
if ! chmod +x "$TEMP_APP/Contents/Resources/convert.sh"; then
    echo "ERROR: Failed to make conversion script executable."
    exit 1
fi

# Reject image targets that can escape the Markdown file's directory or fetch URLs
cat > "$TEMP_APP/Contents/Resources/safe-resources.lua" << 'LUAEOF'
function Image(image)
    local path = image.src
    local lower_path = path:lower()
    local has_scheme = lower_path:match("^%a[%w+.-]*:")
    local is_absolute = path:sub(1, 1) == "/" or path:sub(1, 2) == "//"
    local has_parent = path == ".." or path:match("^%.%./") or path:match("/%.%./") or path:match("/%.%.$")
    local has_encoded_path = lower_path:match("%%2e") or lower_path:match("%%2f") or lower_path:match("%%5c")

    if has_scheme or is_absolute or has_parent or has_encoded_path then
        error("Blocked unsafe image path: " .. path)
    end
end

function Meta(meta)
    if meta.css ~= nil then
        error("Document CSS metadata is not allowed")
    end
end
LUAEOF
if [[ $? -ne 0 ]]; then
    echo "ERROR: Failed to write resource filter."
    exit 1
fi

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
if [[ $? -ne 0 ]]; then
    echo "ERROR: Failed to write default stylesheet."
    exit 1
fi

# Add document types to Info.plist
if ! /usr/libexec/PlistBuddy -c "Print :CFBundleDocumentTypes" "$TEMP_APP/Contents/Info.plist" &> /dev/null; then
    if ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes array" "$TEMP_APP/Contents/Info.plist"; then
        echo "ERROR: Failed to create document type metadata."
        exit 1
    fi
fi

if ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0 dict" "$TEMP_APP/Contents/Info.plist" ||
   ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions array" "$TEMP_APP/Contents/Info.plist" ||
   ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions:0 string md" "$TEMP_APP/Contents/Info.plist" ||
   ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions:1 string markdown" "$TEMP_APP/Contents/Info.plist" ||
   ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeExtensions:2 string mdown" "$TEMP_APP/Contents/Info.plist" ||
   ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeName string Markdown" "$TEMP_APP/Contents/Info.plist" ||
   ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:CFBundleTypeRole string Viewer" "$TEMP_APP/Contents/Info.plist" ||
   ! /usr/libexec/PlistBuddy -c "Add :CFBundleDocumentTypes:0:LSHandlerRank string Default" "$TEMP_APP/Contents/Info.plist"; then
    echo "ERROR: Failed to configure document type metadata."
    exit 1
fi
if ! /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.local.markdowntopdf" "$TEMP_APP/Contents/Info.plist" 2>/dev/null &&
   ! /usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.local.markdowntopdf" "$TEMP_APP/Contents/Info.plist"; then
    echo "ERROR: Failed to configure app bundle identifier."
    exit 1
fi

# Verify temp app was created correctly
if [[ ! -f "$TEMP_APP/Contents/Info.plist" ]] || [[ ! -f "$TEMP_APP/Contents/Resources/convert.sh" ]] || [[ ! -f "$TEMP_APP/Contents/Resources/md2pdf.css" ]] || [[ ! -f "$TEMP_APP/Contents/Resources/safe-resources.lua" ]]; then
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
    exit 1
fi
INSTALL_COMPLETE=true
if ! rm -rf "$INSTALL_STAGE_DIR"; then
    echo "WARNING: Could not remove the previous app backup at: $INSTALL_STAGE_DIR"
else
    INSTALL_STAGE_DIR=""
fi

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
    association_failed=false
    if ! duti -s com.local.markdowntopdf .md all; then
        association_failed=true
    fi
    if ! duti -s com.local.markdowntopdf .markdown all; then
        association_failed=true
    fi
    if ! duti -s com.local.markdowntopdf .mdown all; then
        association_failed=true
    fi
    if [[ "$association_failed" == true ]]; then
        echo "WARNING: Could not set all Markdown file associations."
        echo "Use the manual steps below to finish configuration."
    fi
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
