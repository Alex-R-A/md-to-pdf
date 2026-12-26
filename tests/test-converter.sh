#!/bin/bash
# Tests the converter that install-markdowntopdf.sh puts into the app.
# Run: bash tests/test-converter.sh
# Nothing is installed and no window opens. All files go to a temporary directory.

installer="$(cd "$(dirname "$0")/.." && pwd)/install-markdowntopdf.sh"
for tool in pandoc weasyprint pdftotext python3; do
    if ! command -v "$tool" > /dev/null; then
        echo "ERROR: $tool is required. Install the tools with: brew install pandoc weasyprint poppler python3"
        exit 2
    fi
done
work=$(mktemp -d) || exit 2
trap 'kill "$server" 2> /dev/null; rm -rf "$work"' EXIT
app="$work/app"
docs="$work/my docs"
mkdir -p "$app" "$work/bin" "$work/web" "$work/home" "$docs/images" "$docs/my.project" "$docs/folder.pdf" \
    "$work/custom/Library/Application Support/MarkdownToPDF"

# Build the app resources from the installer, so the tests always cover the shipped code
heredoc() {
    awk -v name="$1" '$0 == name { inside = 0 } inside { print } index($0, "<< \047" name "\047") { inside = 1 }' "$installer"
}
{
    printf '#!/bin/bash\npandoc_bin=%q\nweasyprint_bin=%q\n' "$(command -v pandoc)" "$(command -v weasyprint)"
    heredoc SCRIPT
} > "$app/convert.sh"
heredoc LUAEOF > "$app/safe-resources.lua"
heredoc CSSEOF > "$app/md2pdf.css"
printf '#!/bin/bash\necho "OPEN $3" >> "$LOG"\n' > "$work/bin/open"
printf '#!/bin/bash\necho "DIALOG $2" >> "$LOG"\ncat > /dev/null\n' > "$work/bin/osascript"
chmod +x "$app/convert.sh" "$work/bin/"*

# macOS starts apps in the read-only directory / with a minimal environment
convert() {
    local log="$1" home="$2"
    shift 2
    (cd / && env -i HOME="$home" TMPDIR="$work" LOG="$work/$log.log" PATH="$work/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
        "$app/convert.sh" "$@" 2> /dev/null)
}

# Serve one web image locally, so the tests do not depend on the internet
svg='<svg xmlns="http://www.w3.org/2000/svg" width="90" height="20"><text x="2" y="15" font-size="12">'
echo "${svg}WEBIMAGE</text></svg>" > "$work/web/badge.svg"
(cd "$work/web" && exec python3 -c '
import http.server
server = http.server.HTTPServer(("127.0.0.1", 0), http.server.SimpleHTTPRequestHandler)
print(server.server_port, flush=True)
server.serve_forever()' > "$work/port" 2> /dev/null) &
server=$!
disown "$server"
for _ in $(seq 50); do [[ -s "$work/port" ]] && break; sleep 0.1; done

long_line=$(printf 'word%03d ' $(seq 45))
long_word=$(printf 'x%.0s' $(seq 260))
cd "$docs" || exit 2
echo "${svg}LOCALIMAGE</text></svg>" > images/local.svg
echo "${svg}OUTSIDE</text></svg>" > "$work/outside.svg"
echo "not an image" > images/broken.png
printf '%s\n' '---' 'title: Real Title' '---' '' 'Body text, a [dead link](#nowhere), and a note.[^1]' '' '- [x] done' '- [ ] todo' '' \
    '[^1]: The note.' > basic.md
printf '%s\n' 'Path C:\Users\alex' '## Heading' 'Intro:' '- item' '' 'Use <id> here<br>next <!-- SECRET -->' '' \
    '<details><summary>More</summary>' '' 'hidden part' '' '</details>' '<script>EVIL</script>' > github.md
printf '%s\n' '![a](images/local.svg)' '![b](images/missing.png)' '![c](../outside.svg)' '![d](images/broken.png)' \
    "![e](http://127.0.0.1:$(cat "$work/port")/badge.svg)" '![f](http://127.0.0.1:1/down.png)' > images.md
printf '%s\n' '```' "${long_line}ENDBLOCK" '```' '' "\`${long_word}ENDINLINE\`" '' \
    '| ID | Status | Text | Last |' '|---|---|---|---|' "| 1 | Completed | $long_line | x |" \
    "| 2 | Pending | \`$long_word\` | x |" > wide.md
printf '%s\n' '---' 'css: other.css' '---' 'x' > failing.md
echo "old" > failing.pdf
printf '%%PDF-1.4\ntext only\n' > source.pdf
cp source.pdf source.copy
echo "x" | tee 'odd "name" $x é.md' my.project/README folder.md same.md same.markdown > /dev/null
cp basic.md custom.md
echo 'body { font-size: 20pt; }' > "$work/custom/Library/Application Support/MarkdownToPDF/md2pdf.css"

convert basic "$work/home" "$docs/basic.md" &
convert github "$work/home" "$docs/github.md" &
convert images "$work/home" "$docs/images.md" &
convert wide "$work/home" "$docs/wide.md" &
convert custom "$work/custom" "$docs/custom.md" &
# README comes before its folder: a wrong path for it would otherwise be corrected as a duplicate
convert batch "$work/home" "$docs/my.project/README" "$docs/my.project/" "$docs/failing.md" "$docs/source.pdf" \
    "$docs/folder.md" "$docs/odd \"name\" \$x é.md" "$docs/same.md" "$docs/same.markdown" &
wait

passed=0
failed=0
check() {
    local description="$1"
    shift
    if "$@" > /dev/null 2>&1; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        echo "FAIL: $description"
    fi
}
text() { pdftotext -layout "$1" - | tr -d '\n\f'; }
shows() { text "$1" | grep -qF -- "$2"; }
hides() { [[ -s "$1" ]] && ! shows "$1" "$2"; }
logged() { grep -qF -- "$2" "$work/$1.log"; }
# pdftohtml reports sizes at 1.5 times the point size
font_size() { pdftohtml -xml -i -stdout "$1" | grep -q "<fontspec[^>]* size=\"$2\""; }
# Position of a word in points: word_at file word xMin|yMin
word_at() { pdftotext -bbox "$1" - | sed -n "s/.*$3=\"\([0-9]*\).*>$2<.*/\1/p" | head -n 1; }
less_than() { [[ -n "$1" && -n "$2" && "$1" -lt "$2" ]]; }
all_glyphs_found() { [[ -s "$1" ]] && ! pdffonts "$1" | grep -q LastResort; }
version_result() { (eval "$(sed -n '/^require_version() {/,/^}/p' "$installer")" && require_version pandoc "$1" "pandoc $2"); }
rejects_version() { ! version_result "$1" "$2"; }

check "installer has valid syntax" bash -n "$installer"
check "accepts a newer version with a longer number" version_result 3.8 3.10
check "rejects an older version" rejects_version 3.8 3.7.0.2
check "converts when started in /" logged basic "OPEN $docs/basic.pdf"
check "a dead heading link does not block the PDF" shows basic.pdf "Real Title"
check "bundled stylesheet sets 8pt text" font_size basic.pdf 12
check "Pandoc's own page margins are off" less_than "$(word_at basic.pdf Body xMin)" 80
check "custom stylesheet replaces the bundled one" font_size custom.pdf 30
check "every character has a font" all_glyphs_found basic.pdf
check "task list text is beside its checkbox" less_than "$(word_at basic.pdf todo yMin)" "$(($(word_at basic.pdf "done" yMin) + 20))"
check "backslash text is kept" shows github.pdf 'C:\Users\alex'
check "heading without a blank line is a heading" hides github.pdf "## Heading"
check "list without a blank line is a list" hides github.pdf "- item"
check "unknown tags are printed" shows github.pdf "<id>"
check "HTML comments are hidden" hides github.pdf "SECRET"
check "formatting tags are not printed" hides github.pdf "<br>"
check "scripts are dropped" hides github.pdf "EVIL"
check "text inside <details> is kept" shows github.pdf "hidden part"
check "local image is included" shows images.pdf "LOCALIMAGE"
check "web image is included" shows images.pdf "WEBIMAGE"
check "missing image leaves a note" shows images.pdf "[Image not included: images/missing.png]"
check "image outside the folder leaves a note" shows images.pdf "[Image not included: ../outside.svg]"
check "image outside the folder is not read" hides images.pdf "OUTSIDE"
check "broken image leaves a note" shows images.pdf "[Image not included: images/broken.png]"
check "unreachable image leaves a note" shows images.pdf "[Image not included: http://127.0.0.1:1/down.png]"
check "long code block line stays on the page" shows wide.pdf "ENDBLOCK"
check "long inline code stays on the page" shows wide.pdf "ENDINLINE"
check "long code does not push a table off the page" shows wide.pdf "Last"
check "narrow table columns are not squeezed" shows wide.pdf "Completed"
check "table columns are sized by content" less_than "$(word_at wide.pdf Text xMin)" 200
check "document stylesheet is refused" logged batch "Could not convert failing.md"
check "failed conversion keeps the old PDF" grep -q old failing.pdf
check "source PDF is not overwritten" cmp source.pdf source.copy
check "folder named like the output is reported" logged batch "A folder already exists"
check "dropped folder is reported" logged batch "It is not a file"
check "special characters in a name work" test -s 'odd "name" $x é.pdf'
check "file without extension stays in its folder" test -s my.project/README.pdf
check "same-named sources get separate PDFs" test -s same.pdf -a -s same.markdown.pdf
check "no temporary files are left" bash -c '[[ -z "$(find . -name "*.tmp.*" -o -name "toPdf*")" ]]'

echo "$passed passed, $failed failed"
[[ "$failed" -eq 0 ]]
