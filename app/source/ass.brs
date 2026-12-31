' Advanced SubStation Alpha (.ass, .ssa) parsing. The words, their timing and their
' place on the screen are used; fonts, colors and animation are dropped.
'
' A place is "top", "middle" or "bottom", or for text put at an exact spot
' "alignment,x,y" with x and y as fractions of the picture.

' Goes by content, because media servers do not always name the format correctly.
function parseSubtitles(text as string) as object
    if CreateObject("roRegex", "^\s*\[events\]", "im").IsMatch(text) then return parseAss(text)
    return parseSrt(text)
end function

function parseAss(text as string) as object
    script = newAssScript()
    cues = []
    for each line in subtitleLines(text)
        event = readAssLine(script, line)
        if event <> invalid then
            cue = assCue(event, script)
            if cue <> invalid then
                cue.rank = cues.Count()
                cues.Push(cue)
            end if
        end if
    end for
    ' Events are often grouped by style instead of time.
    cues = joinLetters(cues)
    sortCues(cues)
    return packCues(cues)
end function

' Song lyrics are often drawn letter by letter, each at its own spot and repeated for
' outline and glow. Put such pieces back together: those with the same times and
' height, from left to right. Also removes cues without text.
function joinLetters(cues as object) as object
    result = []
    groups = {}
    for each cue in cues
        if cue.piece = invalid then
            if cue.text <> "" then result.Push(cue)
        else
            spot = cue.place.Split(",")
            cue.x = Val(spot[1])
            cue.left = padNumeral(Int((cue.x + 10) * 100000))
            key = Int(cue.start * 1000 + 0.5).ToStr() + "|" + Int(cue.finish * 1000 + 0.5).ToStr() + "|" + spot[2]
            if groups[key] = invalid then groups[key] = []
            groups[key].Push(cue)
        end if
    end for
    for each key in groups
        group = groups[key]
        group.SortBy("left")
        pieces = []
        text = ""
        inLine = true
        for each cue in group
            isCopy = false
            for i = pieces.Count() - 1 to 0 step -1
                if cue.x - pieces[i].x > 0.002 then exit for
                if cue.piece = pieces[i].piece then isCopy = true
            end for
            if not isCopy then
                ' Different texts at one spot are not parts of a line.
                if pieces.Count() > 0 and cue.x - pieces.Peek().x <= 0.002 then inLine = false
                pieces.Push(cue)
                if cue.piece <> " " or Right(text, 1) <> " " then text = text + cue.piece
            end if
        end for
        if pieces.Count() < 4 or not inLine then
            for each cue in group
                if cue.text <> "" then result.Push(cue)
            end for
        else if text.Trim() <> "" then
            first = pieces[0]
            spot = first.place.Split(",")
            alignment = ((Val(spot[0], 10) - 1) \ 3) * 3 + 2 ' same row, centered
            place = alignment.ToStr() + "," + ((first.x + pieces.Peek().x) / 2).ToStr() + "," + spot[2]
            result.Push({ start: first.start, finish: first.finish, text: text.Trim(), place: place, rank: first.rank })
        end if
    end for
    return result
end function

function newAssScript() as object
    return {
        section: "", width: 384.0, height: 288.0, alignments: {}
        styleColumns: { name: 0, alignment: 18 }
        eventColumns: { start: 1, finish: 2, style: 3, text: 9 }
    }
end function

' Takes in one line. Returns the fields if it is an event to show.
function readAssLine(script as object, line as string) as object
    whole = line
    line = line.Trim()
    if Left(line, 1) = "[" then
        script.section = LCase(line)
        return invalid
    end if
    colon = Instr(1, line, ":")
    if colon = 0 then return invalid
    kind = LCase(Left(line, colon - 1))
    rest = Mid(line, colon + 1)
    if script.section = "[events]" then
        if kind = "dialogue" then return whole.Split(",") ' a space at the end may matter
        if kind = "format" then script.eventColumns = assColumns(rest, ["start", "finish", "text"], script.eventColumns)
    else if script.section = "[script info]" then
        if kind = "playresx" and Val(rest) > 0 then script.width = Val(rest)
        if kind = "playresy" and Val(rest) > 0 then script.height = Val(rest)
    else if kind = "format" then
        script.styleColumns = assColumns(rest, ["name", "alignment"], script.styleColumns)
    else if kind = "style" then
        fields = rest.Split(",")
        if fields.Count() > script.styleColumns.alignment then
            alignment = Val(fields[script.styleColumns.alignment], 10)
            if script.section = "[v4 styles]" then alignment = fromOldAlignment(alignment)
            script.alignments[fields[script.styleColumns.name].Trim()] = alignment
        end if
    end if
    return invalid
end function

function assColumns(list as string, needed as object, fallback as object) as object
    found = {}
    names = list.Split(",")
    for i = 0 to names.Count() - 1
        name = LCase(names[i].Trim())
        if name = "end" then name = "finish"
        found[name] = i
    end for
    for each name in needed
        if found[name] = invalid then return fallback
    end for
    return found
end function

' The first format version counted 1-3 bottom, 5-7 top, 9-11 middle. The current one
' follows the number pad: 1-3 bottom, 4-6 middle, 7-9 top.
function fromOldAlignment(n as integer) as integer
    if n >= 5 and n <= 7 then return n + 2
    if n >= 9 and n <= 11 then return n - 5
    return n
end function

function assCue(fields as object, script as object) as object
    columns = script.eventColumns
    if fields.Count() <= columns.text then return invalid
    start = assSeconds(fields[columns.start])
    finish = assSeconds(fields[columns.finish])
    if start < 0 or finish <= start then return invalid
    style = ""
    if columns.style <> invalid then style = fields[columns.style]
    content = assContent(fields, columns.text, style, script)
    if content.text = "" and content.piece = invalid then return invalid
    return { start: start, finish: finish, text: content.text, place: content.place, piece: content.piece }
end function

' "1:02:03.45"; -1 if it is not a time.
function assSeconds(text as string) as float
    parts = text.Trim().Split(":")
    if parts.Count() <> 3 then return -1.0
    return Val(parts[0]) * 3600 + Val(parts[1]) * 60 + Val(parts[2])
end function

' The words and place of an event. Its text comes last and may contain commas. If it
' may be a part of a line drawn in pieces, piece has it with its spaces.
function assContent(fields as object, textColumn as integer, style as string, script as object) as object
    words = []
    for i = textColumn to fields.Count() - 1
        words.Push(fields[i])
    end for
    raw = words.Join(",")
    alignment = script.alignments[style.Trim().Replace("*", "")]
    if alignment = invalid then alignment = 2
    text = stripAss(raw)
    place = assPlace(raw, alignment, script.width, script.height)
    piece = invalid
    ' A lone space may have been cut off when the file was made.
    if text = "" and not m.assDrawing.IsMatch(raw) then text = " "
    if Len(text) <= 16 and Instr(1, place, ",") > 0 and Instr(1, text, Chr(10)) = 0 then
        if utf8ToCodes(text).Count() <= 4 then piece = text
    end if
    return { text: trimLines(text), place: place, piece: piece }
end function

function assPlace(raw as string, alignment as integer, width as float, height as float) as string
    if Instr(1, raw, "{") > 0 then
        if m.assAlign = invalid then
            m.assAlign = CreateObject("roRegex", "\{[^}]*?\\an([1-9])", "")
            m.assOldAlign = CreateObject("roRegex", "\{[^}]*?\\a(\d+)", "")
            m.assPosition = CreateObject("roRegex", "\{[^}]*?\\pos\s*\(\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)", "")
            m.assMove = CreateObject("roRegex", "\{[^}]*?\\move\s*\([^,)]*,[^,)]*,\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)", "")
        end if
        found = m.assAlign.Match(raw)
        if found.Count() > 1 then
            alignment = Val(found[1], 10)
        else
            found = m.assOldAlign.Match(raw)
            if found.Count() > 1 then alignment = fromOldAlignment(Val(found[1], 10))
        end if
        spot = m.assPosition.Match(raw)
        ' Moving text is shown where it ends up.
        if spot.Count() < 3 then spot = m.assMove.Match(raw)
        if spot.Count() > 2 then return alignment.ToStr() + "," + (Val(spot[1]) / width).ToStr() + "," + (Val(spot[2]) / height).ToStr()
    end if
    if alignment >= 7 then return "top"
    if alignment >= 4 then return "middle"
    return "bottom"
end function

' Remove {override} blocks and vector drawings.
function stripAss(raw as string) as string
    if m.assDrawing = invalid then m.assDrawing = CreateObject("roRegex", ".*\\p(\d+)", "")
    drawing = false
    parts = raw.Split("{")
    text = parts[0]
    for i = 1 to parts.Count() - 1
        pieces = parts[i].Split("}")
        if pieces.Count() = 1 then
            ' Never closed, so it is ordinary text.
            if not drawing then text = text + "{" + parts[i]
        else
            found = m.assDrawing.Match(pieces.Shift())
            if found.Count() > 1 then drawing = Val(found[1]) > 0
            if not drawing then text = text + pieces.Join("}")
        end if
    end for

    return text.Replace("\N", Chr(10)).Replace("\n", " ").Replace("\h", " ")
end function

function trimLines(text as string) as string
    lines = []
    for each line in text.Split(Chr(10))
        line = line.Trim()
        if line <> "" then lines.Push(line)
    end for
    return lines.Join(Chr(10))
end function
