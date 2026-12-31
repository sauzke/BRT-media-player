' SubRip (.srt) parsing, and finding the text to show at a given time.
function parseSrt(text as string) as object
    timing = CreateObject("roRegex", "(\d+):(\d+):(\d+)(?:[.,](\d+))?\s*-->\s*(\d+):(\d+):(\d+)(?:[.,](\d+))?", "")
    cues = []
    cue = invalid
    sorted = true
    for each line in subtitleLines(text)
        t = invalid
        if Instr(1, line, "-->") > 0 then t = timing.Match(line)
        if t <> invalid and t.Count() > 7 then
            closeCue(cues, cue, true)
            cue = { start: srtSeconds(t, 1), finish: srtSeconds(t, 5), lines: [] }
            if cues.Count() > 0 and cues.Peek().start > cue.start then sorted = false
        else if cue <> invalid then
            cue.lines.Push(line.Trim())
        end if
    end for
    closeCue(cues, cue, false)
    if not sorted then sortCues(cues)
    return packCues(cues)
end function

function subtitleLines(text as string) as object
    return text.Replace(Chr(13) + Chr(10), Chr(10)).Replace(Chr(13), Chr(10)).Split(Chr(10))
end function

' By start time; cues that start together keep their order in the file.
sub sortCues(cues as object)
    for i = 0 to cues.Count() - 1
        rank = i
        if cues[i].rank <> invalid then rank = cues[i].rank
        cues[i].order = padNumeral(Int(cues[i].start * 1000 + 0.5)) + padNumeral(rank)
    end for
    cues.SortBy("order")
end sub

function padNumeral(number as integer) as string
    return Right("000000000" + number.ToStr(), 10)
end function

' Turn cues sorted by start into parallel arrays (cheap to pass between threads).
' firsts[i] is the earliest cue still showing when cue i starts.
function packCues(cues as object) as object
    result = { starts: [], ends: [], texts: [], places: [], firsts: [] }
    showing = []
    for i = 0 to cues.Count() - 1
        c = cues[i]
        result.starts.Push(c.start)
        result.ends.Push(c.finish)
        result.texts.Push(c.text)
        result.places.Push(c.place)
        remaining = []
        for each k in showing
            if result.ends[k] > c.start then remaining.Push(k)
        end for
        remaining.Push(i)
        showing = remaining
        result.firsts.Push(showing[0])
    end for
    return result
end function

sub closeCue(cues as object, cue as object, anotherFollows as boolean)
    if cue = invalid then return
    lines = cue.lines
    ' The number line of the next cue was collected as text of this one.
    if anotherFollows and lines.Count() > 0 then
        if CreateObject("roRegex", "^\d+$", "").IsMatch(lines.Peek()) then lines.Pop()
    end if
    raw = lines.Join(Chr(10))
    cue.text = cleanSubtitle(raw)
    ' Some .srt files borrow {\an8} to put a line at the top.
    cue.place = assPlace(raw, 2, 384, 288)
    if cue.text <> "" and cue.finish > cue.start then cues.Push(cue)
end sub

function srtSeconds(t as object, i as integer) as float
    fraction = 0.0
    if t.Count() > i + 3 and t[i + 3] <> invalid and t[i + 3] <> "" then fraction = Val("0." + t[i + 3])
    return Val(t[i]) * 3600 + Val(t[i + 1]) * 60 + Val(t[i + 2]) + fraction
end function

' Remove formatting codes such as <i>, <font ...> and {\an8}.
function cleanSubtitle(text as string) as string
    if m.subtitleTags = invalid then m.subtitleTags = CreateObject("roRegex", "</?(?:i|b|u|s|font|span|ruby|rt)\b[^>]*>|\{\\[^}]*\}", "i")
    text = m.subtitleTags.ReplaceAll(text, "")
    if Instr(1, text, "&") > 0 then
        text = text.Replace("&nbsp;", " ").Replace("&lt;", "<").Replace("&gt;", ">").Replace("&quot;", Chr(34)).Replace("&amp;", "&")
    end if
    return text.Trim()
end function

' What to show at the given time: [{ place, text }], one entry per place.
' (The places are described in ass.brs.)
function visibleCues(cues as object, seconds as float) as object
    lo = 0
    hi = cues.starts.Count() - 1
    while lo <= hi
        middle = (lo + hi) \ 2
        if cues.starts[middle] <= seconds then lo = middle + 1 else hi = middle - 1
    end while
    if hi < 0 then return []
    spoken = { top: [], middle: [], bottom: [] }
    signs = []
    signTexts = []
    for i = cues.firsts[hi] to hi
        if cues.ends[i] > seconds then
            place = cues.places[i]
            text = cues.texts[i]
            if spoken[place] <> invalid then
                pushNew(spoken[place], text)
            else if pushNew(signTexts, text) then
                signs.Push({ place: place, text: text })
            end if
        end if
    end for
    blocks = []
    for each place in ["bottom", "top", "middle"]
        if spoken[place].Count() > 0 then blocks.Push({ place: place, text: spoken[place].Join(Chr(10)) })
    end for
    ' Many tiny signs at once are the letters of an animation, unreadable as plain text.
    whole = []
    for each sign in signs
        if utf8ToCodes(sign.text).Count() > 2 then whole.Push(sign)
    end for
    if signs.Count() - whole.Count() > 4 then signs = whole
    if signs.Count() <= 12 then blocks.Append(signs)
    return blocks
end function

' Outlines and shadows are often made by repeating the same text.
function pushNew(list as object, text as string) as boolean
    for each existing in list
        if existing = text then return false
    end for
    list.Push(text)
    return true
end function
