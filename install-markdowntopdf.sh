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

# Build in temp directory for atomic install
TEMP_APP=$(mktemp -d)/MarkdownToPDF.app
trap 'rm -rf "$(dirname "$TEMP_APP")"' EXIT
if ! mkdir -p "$TEMP_APP/Contents/MacOS"; then
    echo "ERROR: Could not create app bundle directory."
    exit 1
fi

# Check for Automator stub
STUB="/System/Library/CoreServices/Automator Application Stub.app/Contents/MacOS/Automator Application Stub"
if [[ ! -f "$STUB" ]]; then
    echo "ERROR: Automator Application Stub not found."
    echo ""
    echo "Expected location:"
    echo "  $STUB"
    echo ""
    echo "This is a macOS system file. Your macOS installation may be incomplete."
    exit 1
fi

if ! cp "$STUB" "$TEMP_APP/Contents/MacOS/"; then
    echo "ERROR: Could not copy Automator Application Stub."
    exit 1
fi

# Create Info.plist
cat > "$TEMP_APP/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDocumentTypes</key>
	<array>
		<dict>
			<key>CFBundleTypeExtensions</key>
			<array>
				<string>md</string>
				<string>markdown</string>
				<string>mdown</string>
			</array>
			<key>CFBundleTypeName</key>
			<string>Markdown</string>
			<key>CFBundleTypeRole</key>
			<string>Viewer</string>
			<key>LSHandlerRank</key>
			<string>Default</string>
		</dict>
	</array>
	<key>CFBundleExecutable</key>
	<string>Automator Application Stub</string>
	<key>CFBundleIdentifier</key>
	<string>com.local.markdowntopdf</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>MarkdownToPDF</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
</dict>
</plist>
PLIST

# Create workflow
cat > "$TEMP_APP/Contents/document.wflow" << 'WFLOW'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>AMApplicationBuild</key>
	<string>523</string>
	<key>AMApplicationVersion</key>
	<string>2.10</string>
	<key>AMDocumentVersion</key>
	<string>2</string>
	<key>actions</key>
	<array>
		<dict>
			<key>action</key>
			<dict>
				<key>AMAccepts</key>
				<dict>
					<key>Container</key>
					<string>List</string>
					<key>Optional</key>
					<true/>
					<key>Types</key>
					<array>
						<string>com.apple.cocoa.string</string>
					</array>
				</dict>
				<key>AMActionVersion</key>
				<string>2.0.3</string>
				<key>AMApplication</key>
				<array>
					<string>Automator</string>
				</array>
				<key>AMCategory</key>
				<string>AMCategoryUtilities</string>
				<key>AMIconName</key>
				<string>Run_Shell_Script</string>
				<key>AMName</key>
				<string>Run Shell Script</string>
				<key>AMProvides</key>
				<dict>
					<key>Container</key>
					<string>List</string>
					<key>Types</key>
					<array>
						<string>com.apple.cocoa.string</string>
					</array>
				</dict>
				<key>ActionBundlePath</key>
				<string>/System/Library/Automator/Run Shell Script.action</string>
				<key>ActionName</key>
				<string>Run Shell Script</string>
				<key>ActionParameters</key>
				<dict>
					<key>COMMAND_STRING</key>
					<string>export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

css_path="$HOME/Applications/MarkdownToPDF.app/Contents/Resources/md2pdf.css"
errlog=$(mktemp "${TMPDIR:-/tmp}/md2pdf.XXXXXX") || {
    osascript -e 'display dialog "Failed to create temp file" buttons {"OK"} with icon stop'
    exit 1
}
trap 'rm -f "$errlog"' EXIT

for f in "$@"; do
    out="${f%.*}.pdf"

    if pandoc "$f" -o "$out" --pdf-engine=weasyprint --css="$css_path" -f markdown+gfm_auto_identifiers 2>"$errlog"; then
        open -a Preview "$out"
    else
        errmsg=$(head -c 500 "$errlog" | tr -d '\000-\011\013-\037' | sed 's/[\"\\]/\\&/g')
        osascript -e "display dialog \"PDF conversion failed:
$errmsg\" buttons {\"OK\"} with icon stop"
    fi
done</string>
					<key>CheckedForReceivedInput</key>
					<true/>
					<key>inputMethod</key>
					<integer>1</integer>
					<key>shell</key>
					<string>/bin/bash</string>
					<key>source</key>
					<string></string>
				</dict>
				<key>BundleIdentifier</key>
				<string>com.apple.RunShellScript</string>
				<key>CFBundleVersion</key>
				<string>2.0.3</string>
				<key>CanShowSelectedItemsWhenRun</key>
				<false/>
				<key>CanShowWhenRun</key>
				<true/>
				<key>Category</key>
				<array>
					<string>AMCategoryUtilities</string>
				</array>
				<key>Class Name</key>
				<string>RunShellScriptAction</string>
				<key>InputUUID</key>
				<string>0A0C4723-1B91-4B88-B68A-37C9D0E4E5A7</string>
				<key>Keywords</key>
				<array>
					<string>Shell</string>
					<string>Script</string>
					<string>Command</string>
					<string>Run</string>
					<string>Unix</string>
				</array>
				<key>OutputUUID</key>
				<string>E8F1B9C3-2A5F-4D9E-8C1A-6B2F3E4D5C6A</string>
				<key>UUID</key>
				<string>D3F2A1B0-9C8E-7D6F-5A4B-3C2D1E0F9A8B</string>
				<key>UnlocalizedApplications</key>
				<array>
					<string>Automator</string>
				</array>
				<key>arguments</key>
				<dict/>
				<key>isViewVisible</key>
				<integer>1</integer>
				<key>location</key>
				<string>309.000000:253.000000</string>
				<key>nibPath</key>
				<string>/System/Library/Automator/Run Shell Script.action/Contents/Resources/Base.lproj/main.nib</string>
			</dict>
			<key>isViewVisible</key>
			<integer>1</integer>
		</dict>
	</array>
	<key>connectors</key>
	<dict/>
	<key>workflowMetaData</key>
	<dict>
		<key>workflowTypeIdentifier</key>
		<string>com.apple.Automator.application</string>
	</dict>
</dict>
</plist>
WFLOW

# Create CSS file in app bundle
mkdir -p "$TEMP_APP/Contents/Resources"
cat > "$TEMP_APP/Contents/Resources/md2pdf.css" << 'CSSEOF'
body { font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; font-size: 8pt; line-height: 1.5; }
h1, h2, h3, h4, h5, h6 { margin-top: 1.2em; margin-bottom: 0.5em; font-weight: 600; }
h1 { font-size: 16pt; } h2 { font-size: 13pt; } h3 { font-size: 11pt; }
h4, h5, h6 { font-size: 9pt; }
code, pre { font-family: "SF Mono", Menlo, monospace; font-size: 7pt; }
pre { background: #f5f5f5; padding: 8px; border-radius: 4px; overflow-x: auto; }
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

# Verify temp app was created correctly
if [[ ! -f "$TEMP_APP/Contents/Info.plist" ]] || [[ ! -f "$TEMP_APP/Contents/document.wflow" ]] || [[ ! -f "$TEMP_APP/Contents/Resources/md2pdf.css" ]]; then
    echo "ERROR: Failed to create app bundle files."
    exit 1
fi

# Atomic swap: remove old app and move new one into place
rm -rf "$APP_DIR"
if ! mv "$TEMP_APP" "$APP_DIR"; then
    echo "ERROR: Failed to install app bundle."
    exit 1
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