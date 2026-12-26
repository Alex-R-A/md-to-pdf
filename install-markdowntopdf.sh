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

APP_PARENT="$HOME/Applications"
APP_DIR="$APP_PARENT/MarkdownToPDF.app"
INSTALL_LOCK_FILE="$APP_PARENT/.MarkdownToPDF.install.lock"
STAGE_MARKER_NAME=".MarkdownToPDF-owned-stage"
STAGE_MARKER_VALUE="MarkdownToPDF installer stage v1"

if ! mkdir -p "$APP_PARENT"; then
    echo "ERROR: Could not create ~/Applications directory."
    exit 1
fi

# Hold one kernel-managed installer lock for recovery, build, and replacement.
if [[ -L "$INSTALL_LOCK_FILE" ]] || [[ -e "$INSTALL_LOCK_FILE" && ! -f "$INSTALL_LOCK_FILE" ]]; then
    echo "ERROR: Installer lock path is not a regular file: $INSTALL_LOCK_FILE"
    exit 1
fi
exec 9>>"$INSTALL_LOCK_FILE" || {
    echo "ERROR: Could not open installer lock."
    exit 1
}
/usr/bin/lockf -s -t 0 9
case $? in
    0) ;;
    75)
        echo "ERROR: Another MarkdownToPDF installer is running."
        exit 1
        ;;
    *)
        # lockf accepts a file descriptor only on macOS 15 and later
        echo "ERROR: Could not lock the installer. macOS 15 or later is required."
        exit 1
        ;;
esac

path_exists() {
    [[ -e "$1" || -L "$1" ]]
}

app_bundle_executable() {
    local candidate="$1"
    local executable_name
    executable_name=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$candidate/Contents/Info.plist" 2>/dev/null) || return 1
    case "$executable_name" in
        ""|.|..|*/*) return 1 ;;
    esac
    printf '%s\n' "$candidate/Contents/MacOS/$executable_name"
}

app_bundle_is_valid() {
    local candidate="$1"
    local executable
    executable=$(app_bundle_executable "$candidate") || return 1
    [[ -d "$candidate" ]] &&
        [[ ! -L "$candidate" ]] &&
        [[ -f "$candidate/Contents/Info.plist" ]] &&
        [[ -x "$executable" ]] &&
        [[ -f "$candidate/Contents/Resources/convert.sh" ]] &&
        [[ -f "$candidate/Contents/Resources/md2pdf.css" ]] &&
        [[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$candidate/Contents/Info.plist" 2>/dev/null)" == "com.local.markdowntopdf" ]] &&
        /usr/bin/codesign --verify --deep --strict "$candidate" &> /dev/null
}

new_app_bundle_is_valid() {
    app_bundle_is_valid "$1" &&
        [[ -f "$1/Contents/Resources/safe-resources.lua" ]]
}

stage_entries_are_known() {
    local stage_dir="$1"
    local staged_app="$2"
    local previous_app="$3"
    local marker="$stage_dir/$STAGE_MARKER_NAME"
    local entry
    local entries=()

    shopt -s dotglob nullglob
    entries=("$stage_dir"/*)
    shopt -u dotglob nullglob
    for entry in "${entries[@]}"; do
        [[ "$entry" == "$staged_app" || "$entry" == "$previous_app" || "$entry" == "$marker" ]] || return 1
    done
}

remove_stage_bundle() {
    local bundle="$1"
    path_exists "$bundle" || return 0
    if ! rm -rf "$bundle"; then
        echo "ERROR: Could not remove interrupted installation bundle: $bundle"
        return 1
    fi
}

close_stage_directory() {
    local stage_dir="$1"
    local marker="$stage_dir/$STAGE_MARKER_NAME"
    if path_exists "$marker" && ! rm "$marker"; then
        echo "ERROR: Could not remove installation stage marker: $marker"
        return 1
    fi
    if ! rmdir "$stage_dir"; then
        echo "ERROR: Could not remove empty installation stage: $stage_dir"
        return 1
    fi
}

restore_previous_app() {
    local previous_app="$1"
    if [[ ! -d "$previous_app" || -L "$previous_app" ]]; then
        echo "ERROR: Previous app backup is not a bundle directory: $previous_app"
        return 1
    fi
    if ! mv "$previous_app" "$APP_DIR"; then
        echo "ERROR: Could not restore previous app bundle from: $previous_app"
        return 1
    fi
}

recover_install_stage() {
    local stage_dir="$1"
    local staged_app="$stage_dir/MarkdownToPDF.app"
    local previous_app="$stage_dir/Previous-MarkdownToPDF.app"
    local marker="$stage_dir/$STAGE_MARKER_NAME"
    local app_present=false
    local staged_present=false
    local previous_present=false

    if ! path_exists "$marker"; then
        if rmdir "$stage_dir" 2>/dev/null; then
            echo "Removed empty interrupted installation stage: $stage_dir"
            return
        fi
        echo "ERROR: Unowned installation stage was preserved for manual inspection: $stage_dir"
        return 1
    fi
    if [[ ! -f "$marker" || -L "$marker" ]] || [[ "$(<"$marker")" != "$STAGE_MARKER_VALUE" ]]; then
        echo "ERROR: Invalid installation stage marker; the stage was preserved: $stage_dir"
        return 1
    fi
    if ! stage_entries_are_known "$stage_dir" "$staged_app" "$previous_app"; then
        echo "ERROR: Installation stage contains unexpected files: $stage_dir"
        return 1
    fi

    path_exists "$APP_DIR" && app_present=true
    path_exists "$staged_app" && staged_present=true
    path_exists "$previous_app" && previous_present=true
    echo "Recovering interrupted MarkdownToPDF installation from: $stage_dir"

    if [[ "$app_present" == true && "$staged_present" == true && "$previous_present" == true ]]; then
        echo "ERROR: Installation recovery state is ambiguous; all bundles were preserved."
        return 1
    fi

    if [[ "$app_present" == false && "$previous_present" == true ]]; then
        restore_previous_app "$previous_app" || return 1
        app_present=true
    elif [[ "$app_present" == true && "$previous_present" == true ]]; then
        if new_app_bundle_is_valid "$APP_DIR"; then
            remove_stage_bundle "$previous_app" || return 1
        else
            if [[ ! -d "$previous_app" || -L "$previous_app" ]]; then
                echo "ERROR: Previous app backup is not restorable; both paths were preserved."
                return 1
            fi
            remove_stage_bundle "$APP_DIR" || return 1
            restore_previous_app "$previous_app" || return 1
        fi
    fi

    if [[ "$staged_present" == true ]]; then
        remove_stage_bundle "$staged_app" || return 1
    fi
    close_stage_directory "$stage_dir"
}

# Recover the single random stage left by an interrupted installer.
interrupted_stages=()
shopt -s nullglob
stage_candidates=("$APP_PARENT"/.MarkdownToPDF.install.??????)
shopt -u nullglob
for stage_candidate in "${stage_candidates[@]}"; do
    if [[ ! -d "$stage_candidate" || -L "$stage_candidate" ]]; then
        echo "ERROR: Unexpected installation stage path: $stage_candidate"
        exit 1
    fi
    interrupted_stages+=("$stage_candidate")
done

if (( ${#interrupted_stages[@]} > 1 )); then
    echo "ERROR: Multiple interrupted installation stages require manual inspection:"
    printf '  %s\n' "${interrupted_stages[@]}"
    exit 1
fi
if (( ${#interrupted_stages[@]} == 1 )); then
    recover_install_stage "${interrupted_stages[0]}" || exit 1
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

PANDOC_BIN=$(command -v pandoc)
WEASYPRINT_BIN=$(command -v weasyprint)
if [[ "$PANDOC_BIN" != /* || ! -x "$PANDOC_BIN" ]]; then
    echo "ERROR: pandoc must resolve to an absolute executable path."
    exit 1
fi
if [[ "$WEASYPRINT_BIN" != /* || ! -x "$WEASYPRINT_BIN" ]]; then
    echo "ERROR: weasyprint must resolve to an absolute executable path."
    exit 1
fi

# Older versions convert plain text but fail on every document that contains an image
require_version() {
    local name="$1"
    local minimum="$2"
    local version="$3"
    version="${version%%$'\n'*}"
    version="${version##* }"
    if [[ "$(printf '%s\n' "$minimum" "$version" | sort -V | head -n 1)" != "$minimum" ]]; then
        echo "ERROR: $name $minimum or later is required, but version ${version:-unknown} is installed."
        echo "Upgrade it with: brew upgrade $name"
        exit 1
    fi
}
require_version pandoc 3.8 "$("$PANDOC_BIN" --version 2> /dev/null)"
require_version weasyprint 68.1 "$("$WEASYPRINT_BIN" --version 2> /dev/null)"

# Create app bundle
echo "Creating $APP_DIR..."

# Check if the app executable is currently running. A bundle without a readable
# executable name cannot be launched, so it is replaced without this check.
if app_executable=$(app_bundle_executable "$APP_DIR"); then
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
STAGED_APP=""
BACKUP_APP=""
PUBLISHED_NEW=false
INSTALL_COMPLETE=false

cleanup_install() {
    if [[ -n "$INSTALL_STAGE_DIR" && "$INSTALL_COMPLETE" != true ]]; then
        rollback_ready=true
        if path_exists "$BACKUP_APP"; then
            if [[ ! -d "$BACKUP_APP" || -L "$BACKUP_APP" ]]; then
                echo "ERROR: Previous app backup is not restorable; installation paths were preserved." >&2
                rollback_ready=false
            elif path_exists "$APP_DIR" && ! rm -rf "$APP_DIR"; then
                echo "ERROR: Failed to remove incomplete app bundle: $APP_DIR" >&2
                rollback_ready=false
            fi
            if [[ "$rollback_ready" == true ]] && ! mv "$BACKUP_APP" "$APP_DIR"; then
                echo "ERROR: Failed to restore previous app bundle from: $BACKUP_APP" >&2
                rollback_ready=false
            fi
        elif [[ "$PUBLISHED_NEW" == true ]] && path_exists "$APP_DIR"; then
            if ! rm -rf "$APP_DIR"; then
                echo "ERROR: Failed to remove incomplete app bundle: $APP_DIR" >&2
                rollback_ready=false
            fi
        fi
        if [[ "$rollback_ready" == true ]]; then
            if ! remove_stage_bundle "$STAGED_APP"; then
                rollback_ready=false
            fi
        fi
        if [[ "$rollback_ready" == true ]] && path_exists "$INSTALL_STAGE_DIR" && ! close_stage_directory "$INSTALL_STAGE_DIR"; then
            echo "ERROR: Failed to close installation stage: $INSTALL_STAGE_DIR" >&2
        fi
    fi
    rm -rf "$TEMP_DIR"
}
trap cleanup_install EXIT
trap 'exit 1' HUP INT TERM

if ! cat > "$TEMP_DIR/md2pdf.applescript" << 'APPLESCRIPT'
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
then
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
if ! {
cat << 'SCRIPT_HEADER'
#!/bin/bash
SCRIPT_HEADER
printf 'pandoc_bin=%q\n' "$PANDOC_BIN"
printf 'weasyprint_bin=%q\n' "$WEASYPRINT_BIN"
cat << 'SCRIPT'

css_path="$(dirname "$0")/md2pdf.css"
custom_css_path="$HOME/Library/Application Support/MarkdownToPDF/md2pdf.css"
[[ -f "$custom_css_path" ]] && css_path="$custom_css_path"
filter_path="$(dirname "$0")/safe-resources.lua"

# Pandoc Markdown, adjusted to match GitHub where the two would drop or flatten content
markdown_format="markdown+gfm_auto_identifiers+lists_without_preceding_blankline+autolink_bare_uris"
markdown_format+="-blank_before_header-blank_before_blockquote-raw_tex-raw_attribute"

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
        [[ -e "$generated_output" && -e "$candidate" && "$generated_output" -ef "$candidate" ]] && return 0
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
    source_dir=$(dirname "$f")
    name="${f##*/}"
    out="${f%"$name"}${name%.*}.pdf"
    if output_already_used "$out"; then
        out="${f}.pdf"
        suffix=2
        while output_already_used "$out"; do
            out="${f}.${suffix}.pdf"
            suffix=$((suffix + 1))
        done
    fi
    generated_outputs+=("$out")
    if [[ ! -f "$f" ]]; then
        errmsg="It is not a file."
    elif [[ "$f" -ef "$out" ]]; then
        errmsg="The PDF would overwrite the source file."
    elif [[ -d "$out" ]]; then
        errmsg="A folder already exists at $out."
    elif ! temp_output_dir=$(mktemp -d "${out}.tmp.XXXXXX"); then
        errmsg="Could not create temporary PDF beside the output file."
    # Pandoc writes temporary files to the working directory, which is the read-only / for an app.
    # The source directory is writable here and also makes relative links resolve correctly.
    elif (cd "$source_dir" && "$pandoc_bin" "$f" -o "$temp_output_dir/output.pdf" \
        --from="$markdown_format" \
        --standalone \
        --metadata=document-css=false \
        --embed-resources \
        --resource-path="$source_dir" \
        --lua-filter="$filter_path" \
        --pdf-engine="$weasyprint_bin" \
        --pdf-engine-opt=--allowed-protocols=data \
        --pdf-engine-opt="--stylesheet=$css_path") 2>"$err_log"; then
        # A link to a missing heading is logged as an error but does not affect the page
        errmsg=$(grep '^[[:space:]]*ERROR:' "$err_log" | grep -v 'ERROR: No anchor #' | head -c 500 | tr -d '\000-\011\013-\037')
        if [[ -z "$errmsg" ]]; then
            if mv -f "$temp_output_dir/output.pdf" "$out"; then
                rm -rf "$temp_output_dir"
                temp_output_dir=""
                if ! open -a Preview "$out"; then
                    show_dialog "PDF created at $out, but Preview could not be opened."
                fi
                continue
            fi
            errmsg="Could not replace the output PDF."
        fi
    else
        errmsg=$(head -c 500 "$err_log" | tr -d '\000-\011\013-\037')
        [[ -z "$errmsg" ]] && errmsg="Pandoc exited without an error message."
    fi
    [[ -n "$temp_output_dir" ]] && rm -rf "$temp_output_dir"
    temp_output_dir=""
    show_dialog "Could not convert ${name:-$f}: $errmsg"
done
SCRIPT
} > "$TEMP_APP/Contents/Resources/convert.sh"; then
    echo "ERROR: Failed to write conversion script."
    exit 1
fi
if ! chmod +x "$TEMP_APP/Contents/Resources/convert.sh"; then
    echo "ERROR: Failed to make conversion script executable."
    exit 1
fi

# Embed images and restrict raw HTML to tags that cannot load resources or run code
if ! cat > "$TEMP_APP/Contents/Resources/safe-resources.lua" << 'LUAEOF'
local function set_of(names)
    local set = {}
    for name in names:gmatch("%w+") do
        set[name] = true
    end
    return set
end

-- HTML tags that cannot load a resource or run code
local safe_tags = set_of([[
    a abbr b big blockquote br caption center cite code col colgroup dd del details dfn div dl dt em
    figcaption figure font h1 h2 h3 h4 h5 h6 hr i ins kbd li mark ol p q s samp small span strike strong
    sub summary sup table tbody td tfoot th thead tr tt u ul var
]])

local dropped_tags = set_of([[
    audio base embed iframe link meta noscript object picture script source style svg template track video
]])

-- Local images must stay inside the Markdown file's directory
local function is_allowed(path)
    local lower_path = path:lower()
    local scheme = lower_path:match("^(%a[%w+.-]*):")
    if scheme then
        return scheme == "http" or scheme == "https" or scheme == "data"
    end
    local is_absolute = path:sub(1, 1) == "/"
    local has_parent = ("/" .. path .. "/"):find("/../", 1, true)
    local has_encoded_path = lower_path:match("%%2e") or lower_path:match("%%2f") or lower_path:match("%%5c")
    return not (is_absolute or has_parent or has_encoded_path)
end

-- pandoc.image is absent from older Pandoc versions and does not recognize BMP
local function is_image(mime_type, contents)
    if not (contents and mime_type and mime_type:match("^image/")) then
        return false
    end
    return pandoc.image == nil or contents:sub(1, 2) == "BM" or pandoc.image.format(contents) ~= nil
end

-- Embed the image, or leave visible text in its place when that is not possible
function Image(image)
    local path = image.src
    if is_allowed(path) then
        local ok, mime_type, contents = pcall(pandoc.mediabag.fetch, path)
        if ok and is_image(mime_type, contents) then
            pandoc.mediabag.insert(path, mime_type, contents)
            return nil
        end
    end
    local name = path:lower():match("^data:") and "embedded data" or path
    return pandoc.Emph("[Image not included: " .. name .. "]")
end

local function filter_html(raw)
    local tag = raw.text:match("^</?(%a%w*)[%s/>]")
    tag = tag and tag:lower()
    if raw.text:match("^<!") or dropped_tags[tag] then
        return {}
    end
    if tag == "pre" then
        -- Pandoc keeps a whole <pre> element as one raw block
        return pandoc.read(raw.text, "html").blocks
    end
    if tag == "img" then
        local images = {}
        pandoc.read(raw.text, "html"):walk({ Image = function(image) images[1] = image end })
        if images[1] then
            return Image(images[1]) or images[1]
        end
    end
    if safe_tags[tag] and raw.text:match("^<[^<]*>$") then
        return nil
    end
    -- Not HTML, for example a <placeholder> in prose
    return pandoc.Str(raw.text)
end

RawInline = filter_html

function RawBlock(raw)
    local result = filter_html(raw)
    if pandoc.utils.type(result) == "Inline" then
        return pandoc.Plain({ result })
    end
    return result
end

-- Pandoc sizes the columns of wide tables by their dashes. Let the content decide, as on GitHub.
function Table(table)
    table.colspecs = table.colspecs:map(function(spec) return { spec[1], nil } end)
    return table
end

function Meta(meta)
    if meta.css ~= nil then
        error("Document CSS metadata is not allowed", 0)
    end
end
LUAEOF
then
    echo "ERROR: Failed to write resource filter."
    exit 1
fi

# Create CSS file
if ! cat > "$TEMP_APP/Contents/Resources/md2pdf.css" << 'CSSEOF'
body { font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; font-size: 8pt; line-height: 1.5; overflow-wrap: break-word; }
h1, h2, h3, h4, h5, h6 { margin-top: 1.2em; margin-bottom: 0.5em; font-weight: 600; }
h1 { font-size: 16pt; } h2 { font-size: 13pt; } h3 { font-size: 11pt; }
h4, h5, h6 { font-size: 9pt; }
code, pre { font-family: "SF Mono", Menlo, monospace; font-size: 7pt; }
pre { background: #f5f5f5; padding: 8px; border-radius: 4px; white-space: pre-wrap; }
code { background: #f0f0f0; padding: 1px 4px; border-radius: 2px; overflow-wrap: anywhere; }
pre code { background: none; padding: 0; }
a { color: #0066cc; text-decoration: underline; overflow-wrap: anywhere; }
blockquote { margin: 1em 0; padding-left: 1em; border-left: 3px solid #ccc; color: #555; }
table { border-collapse: collapse; margin: 1em 0; }
th, td { border: 1px solid #ddd; padding: 6px 10px; text-align: left; }
th { background: #f5f5f5; font-weight: 600; }
ul, ol { margin: 0.5em 0; padding-left: 1.5em; }
hr { border: none; border-top: 1px solid #ddd; margin: 1.5em 0; }
img { max-width: 100%; height: auto; }
.task-list input[type="checkbox"] { display: inline-block; }
.footnote-back { display: none; }
CSSEOF
then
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

# Stage the new app in a recoverable directory on the destination filesystem.
INSTALL_STAGE_DIR=$(mktemp -d "$APP_PARENT/.MarkdownToPDF.install.XXXXXX") || {
    echo "ERROR: Could not create installation stage."
    exit 1
}
STAGED_APP="$INSTALL_STAGE_DIR/MarkdownToPDF.app"
BACKUP_APP="$INSTALL_STAGE_DIR/Previous-MarkdownToPDF.app"
if ! printf '%s\n' "$STAGE_MARKER_VALUE" > "$INSTALL_STAGE_DIR/$STAGE_MARKER_NAME"; then
    echo "ERROR: Could not write installation stage marker."
    exit 1
fi
if ! mv "$TEMP_APP" "$STAGED_APP"; then
    echo "ERROR: Failed to stage app bundle."
    exit 1
fi
if ! new_app_bundle_is_valid "$STAGED_APP"; then
    echo "ERROR: Staged app bundle failed validation."
    exit 1
fi

if path_exists "$APP_DIR"; then
    if [[ ! -d "$APP_DIR" || -L "$APP_DIR" ]]; then
        echo "ERROR: Existing app path is not an app bundle directory: $APP_DIR"
        exit 1
    fi
    if ! mv "$APP_DIR" "$BACKUP_APP"; then
        echo "ERROR: Failed to preserve existing app bundle."
        exit 1
    fi
fi

if ! mv "$STAGED_APP" "$APP_DIR"; then
    echo "ERROR: Failed to install app bundle."
    exit 1
fi
PUBLISHED_NEW=true
if ! new_app_bundle_is_valid "$APP_DIR"; then
    echo "ERROR: Installed app bundle failed validation."
    exit 1
fi
INSTALL_COMPLETE=true
if ! remove_stage_bundle "$BACKUP_APP"; then
    echo "WARNING: Previous app backup was retained at: $BACKUP_APP"
elif ! close_stage_directory "$INSTALL_STAGE_DIR"; then
    echo "WARNING: Could not remove installation stage: $INSTALL_STAGE_DIR"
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
    echo "Setting MarkdownToPDF as default for Markdown files..."
    association_failed=false
    for extension in md markdown mdown; do
        # duti cannot set .mdown, which has no registered macOS type, but the app's own
        # declaration already makes it the handler there. Check the result before warning.
        if ! duti -s com.local.markdowntopdf ".$extension" all 2> /dev/null &&
           [[ "$(duti -x "$extension" 2> /dev/null)" != *com.local.markdowntopdf* ]]; then
            association_failed=true
        fi
    done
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
