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
