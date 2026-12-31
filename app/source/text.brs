' Text preparation for on-screen display.
'
' A Roku Label draws characters strictly left to right and does not join Arabic
' letters, so right-to-left text is shaped and reordered here before display.
' All work is done on arrays of Unicode code points.

function utf8ToCodes(text as string) as object
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(text)
    codes = []
    i = 0
    n = bytes.Count()
    while i < n
        b = bytes[i]
        if b < &h80 then
            code = b : extra = 0
        else if b < &hE0 then
            code = b and &h1F : extra = 1
        else if b < &hF0 then
            code = b and &h0F : extra = 2
        else
            code = b and &h07 : extra = 3
        end if
        for k = 1 to extra
            if i + k < n then code = code * 64 + (bytes[i + k] and &h3F)
        end for
        codes.Push(code)
        i = i + extra + 1
    end while
    return codes
end function

sub pushUtf8(bytes as object, code as integer)
    if code < &h80 then
        bytes.Push(code)
    else if code < &h800 then
        bytes.Push(&hC0 or (code \ 64))
        bytes.Push(&h80 or (code and &h3F))
    else if code < &h10000 then
        bytes.Push(&hE0 or (code \ 4096))
        bytes.Push(&h80 or ((code \ 64) and &h3F))
        bytes.Push(&h80 or (code and &h3F))
    else
        bytes.Push(&hF0 or (code \ 262144))
        bytes.Push(&h80 or ((code \ 4096) and &h3F))
        bytes.Push(&h80 or ((code \ 64) and &h3F))
        bytes.Push(&h80 or (code and &h3F))
    end if
end sub

function codesToUtf8(codes as object) as string
    bytes = CreateObject("roByteArray")
    for each code in codes
        pushUtf8(bytes, code)
    end for
    return bytes.ToAsciiString()
end function

function isRtlCode(c as integer) as boolean
    return (c >= &h590 and c <= &h8FF) or (c >= &hFB1D and c <= &hFDFF) or (c >= &hFE70 and c <= &hFEFC)
end function

' Marks that sit on the letter before them and must stay with it.
function isCombining(c as integer) as boolean
    if c < &h300 then return false
    if c <= &h36F then return true
    if c < &h591 or c > &h6ED then return false
    if c <= &h5C7 then return c <> &h5BE and c <> &h5C0 and c <> &h5C3 and c <> &h5C6
    if c >= &h610 and c <= &h61A then return true
    if (c >= &h64B and c <= &h65F) or c = &h670 then return true
    return c >= &h6D6 and c <> &h6DD and c <> &h6DE and c <> &h6E5 and c <> &h6E6 and c <> &h6E9
end function

' Invisible direction controls; the reordering below makes them unnecessary.
function isDirectionControl(c as integer) as boolean
    return c = &h200B or c = &h200E or c = &h200F or (c >= &h202A and c <= &h202E) or (c >= &h2066 and c <= &h2069) or c = &hFEFF
end function

function isDigitCode(c as integer) as boolean
    return (c >= &h30 and c <= &h39) or (c >= &h660 and c <= &h669) or (c >= &h6F0 and c <= &h6F9)
end function

' Join decomposed Korean and Japanese (macOS drives store names that way).
function composeCodes(codes as object) as object
    out = []
    for each c in codes
        last = out.Count() - 1
        done = false
        if last >= 0 then
            p = out[last]
            if c >= &h1161 and c <= &h1175 and p >= &h1100 and p <= &h1112 then
                out[last] = &hAC00 + ((p - &h1100) * 21 + (c - &h1161)) * 28
                done = true
            else if c > &h11A7 and c <= &h11C2 and p >= &hAC00 and p <= &hD7A3 and (p - &hAC00) mod 28 = 0 then
                out[last] = p + (c - &h11A7)
                done = true
            else if c = &h3099 or c = &h309A then
                if p = &h3046 or p = &h30A6 then
                    if p = &h3046 then out[last] = &h3094 else out[last] = &h30F4
                else
                    out[last] = p + (c - &h3098)
                end if
                done = true
            end if
        end if
        if not done then out.Push(c)
    end for
    return out
end function

function arabicTable() as object
    if m.arabicTable = invalid then m.arabicTable = ParseJson(ReadAsciiFile("pkg:/data/arabic.json"))
    return m.arabicTable
end function

' Replace Arabic letters by the glyph for their position in the word.
function shapeArabic(codes as object) as object
    table = arabicTable()
    forms = table.forms
    n = codes.Count()
    out = []
    prevJoins = false ' does the previous letter connect forward?
    i = 0
    while i < n
        c = codes[i]
        f = forms[c.ToStr()]
        if isCombining(c) then
            out.Push(c)
        else if f = invalid then
            ' Tatweel and ZWJ connect on both sides; anything else breaks the word.
            prevJoins = (c = &h640 or c = &h200D)
            if c <> &h200C and c <> &h200D then out.Push(c)
        else
            j = i + 1
            while j < n and isCombining(codes[j])
                j = j + 1
            end while
            nextCode = 0
            if j < n then nextCode = codes[j]
            lig = invalid
            if c = &h644 then lig = table.lam_alef[nextCode.ToStr()]
            if lig <> invalid then
                if prevJoins then out.Push(lig[1]) else out.Push(lig[0])
                for k = i + 1 to j - 1
                    out.Push(codes[k])
                end for
                prevJoins = false
                i = j
            else
                nextForms = forms[nextCode.ToStr()]
                nextJoins = nextCode = &h640 or nextCode = &h200D
                if nextForms <> invalid then nextJoins = nextForms[1] <> 0
                index = 0
                if prevJoins and f[1] <> 0 then index = 1
                joinsNext = f[2] <> 0 and nextJoins
                if joinsNext then index = index + 2
                if f[index] <> 0 then out.Push(f[index]) else out.Push(c)
                prevJoins = joinsNext
            end if
        end if
        i = i + 1
    end while
    return out
end function

function mirrorCode(c as integer) as integer
    if m.mirrorMap = invalid then
        m.mirrorMap = {}
        pairs = [&h28, &h29, &h3C, &h3E, &h5B, &h5D, &h7B, &h7D, &hAB, &hBB, &h2039, &h203A]
        for i = 0 to pairs.Count() - 1 step 2
            m.mirrorMap[pairs[i].ToStr()] = pairs[i + 1]
            m.mirrorMap[pairs[i + 1].ToStr()] = pairs[i]
        end for
    end if
    other = m.mirrorMap[c.ToStr()]
    if other = invalid then return c
    return other
end function

' Put one line of mixed-direction text into left-to-right drawing order: a
' compact form of the Unicode bidirectional algorithm without embeddings.
function reorderBidi(codes as object) as object
    clusters = [] ' a letter plus its marks
    kinds = []    ' L, R, N (number) or O (space and punctuation)
    letterBalance = 0
    for each c in codes
        if isCombining(c) and clusters.Count() > 0 then
            clusters.Peek().Push(c)
        else
            clusters.Push([c])
            if isDigitCode(c) then
                kinds.Push("N")
            else if c = &h60C or c = &h61B or c = &h61F or c = &h66A or c = &h6D4 then
                kinds.Push("O")
            else if isRtlCode(c) then
                kinds.Push("R")
                letterBalance = letterBalance + 1
            else if (c >= &h41 and c <= &h5A) or (c >= &h61 and c <= &h7A) or (c >= &hC0 and c < &h2000 and c <> &hD7 and c <> &hF7) or (c >= &h3040 and c < &hFE00) then
                kinds.Push("L")
                letterBalance = letterBalance - 1
            else
                kinds.Push("O")
            end if
        end if
    end for
    n = clusters.Count()
    if n = 0 then return codes

    ' Keep separators inside numbers and signs next to them: 10:30, 3.5, 50%, $20
    ' (after Arabic letters the standard leaves signs and hyphens outside).
    arabic = false
    for i = 0 to n - 1
        if kinds[i] = "R" then
            arabic = clusters[i][0] >= &h600 and not (clusters[i][0] >= &hFB1D and clusters[i][0] <= &hFB4F)
        else if kinds[i] = "L" then
            arabic = false
        else if kinds[i] = "O" then
            c = clusters[i][0]
            before = i > 0 and kinds[i - 1] = "N"
            after = i < n - 1 and kinds[i + 1] = "N"
            if before and after and (c = &h2C or c = &h2E or c = &h3A or c = &h2F or (c = &h2D and not arabic)) then kinds[i] = "N"
            if not arabic and (before or after) and (c = &h25 or c = &h24 or c = &hA3 or c = &h20AC) then kinds[i] = "N"
        end if
    end for

    base = 0
    if letterBalance > 0 then base = 1
    levels = []
    strong = "L"
    if base = 1 then strong = "R"
    start = strong
    for i = 0 to n - 1
        kind = kinds[i]
        if kind = "R" then
            levels.Push(1) : strong = "R"
        else if kind = "L" then
            levels.Push(base * 2) : strong = "L"
        else if kind = "N" then
            if base = 1 or strong = "R" then levels.Push(2) else levels.Push(0)
        else
            levels.Push(-1)
        end if
    end for
    ' Spaces and punctuation follow their neighbours if both sides agree.
    i = 0
    before = start
    while i < n
        if levels[i] >= 0 then
            before = kinds[i]
            if before = "N" and levels[i] = 2 and not numberInLatin(kinds, i) then before = "R"
            if before = "N" then before = "L"
            i = i + 1
        else
            j = i
            while j < n and levels[j] < 0
                j = j + 1
            end while
            after = start
            if j < n then
                after = kinds[j]
                if after = "N" then
                    if before = "L" then after = "L" else after = "R"
                end if
            end if
            level = base
            if before = after then
                if before = "R" then level = 1 else level = base * 2
            end if
            for k = i to j - 1
                levels[k] = level
            end for
            i = j
        end if
    end while

    order = []
    for i = 0 to n - 1
        order.Push(i)
    end for
    for level = 2 to 1 step -1
        i = 0
        while i < n
            if levels[order[i]] >= level then
                j = i
                while j < n - 1
                    if levels[order[j + 1]] < level then exit while
                    j = j + 1
                end while
                lo = i : hi = j
                while lo < hi
                    swap = order[lo] : order[lo] = order[hi] : order[hi] = swap
                    lo = lo + 1 : hi = hi - 1
                end while
                i = j + 1
            else
                i = i + 1
            end if
        end while
    end for

    out = []
    for each index in order
        for each c in clusters[index]
            if levels[index] = 1 then out.Push(mirrorCode(c)) else out.Push(c)
        end for
    end for
    return out
end function

' Is the number at i part of a Latin phrase ("iPhone 12") rather than an RTL one?
function numberInLatin(kinds as object, i as integer) as boolean
    while i > 0
        i = i - 1
        if kinds[i] = "L" then return true
        if kinds[i] = "R" then return false
    end while
    return false
end function

' Some Indic, Burmese and Khmer vowel signs are typed after a consonant but
' written before it.
function reorderVowels(codes as object) as object
    if m.vowelTable = invalid then
        m.vowelTable = { before: {}, split: {} }
        for each c in [&h93F, &h9BF, &h9C7, &h9C8, &hA3F, &hABF, &hBC6, &hBC7, &hBC8, &hD46, &hD47, &hD48, &hDD9, &hDDB, &h1031, &h17C1, &h17C2, &h17C3]
            m.vowelTable.before[c.ToStr()] = true
        end for
        ' Vowels drawn on both sides of the consonant.
        for each s in [[&h9CB, &h9C7, &h9BE], [&h9CC, &h9C7, &h9D7], [&hBCA, &hBC6, &hBBE], [&hBCB, &hBC7, &hBBE], [&hBCC, &hBC6, &hBD7], [&hD4A, &hD46, &hD3E], [&hD4B, &hD47, &hD3E]]
            m.vowelTable.split[s[0].ToStr()] = [s[1], s[2]]
        end for
    end if
    out = []
    for each c in codes
        first = c
        second = 0
        halves = m.vowelTable.split[c.ToStr()]
        if halves <> invalid then
            first = halves[0]
            second = halves[1]
        end if
        out.Push(first)
        if m.vowelTable.before.DoesExist(first.ToStr()) and out.Count() > 1 then
            ' Step back over the consonant and any joined to it.
            i = out.Count() - 2
            if isNukta(out[i]) and i > 0 then i = i - 1
            while i >= 2 and isJoiner(out[i - 1])
                i = i - 2
                if isNukta(out[i]) and i > 0 then i = i - 1
            end while
            for k = out.Count() - 1 to i + 1 step -1
                out[k] = out[k - 1]
            end for
            out[i] = first
        end if
        if second > 0 then out.Push(second)
    end for
    return out
end function

function isNukta(c as integer) as boolean
    return c = &h93C or c = &h9BC or c = &hA3C or c = &hABC
end function

function isJoiner(c as integer) as boolean
    return c = &h94D or c = &h9CD or c = &hA4D or c = &hACD or c = &h17D2 or c = &h1039
end function

' Clean and shape text; the result is still in reading order so it can be wrapped.
function prepareCodes(text as string, rtl as boolean) as object
    codes = []
    special = false
    hasRtl = false
    indic = false
    for each c in utf8ToCodes(text)
        if not isDirectionControl(c) then
            codes.Push(c)
            if (c >= &h1100 and c <= &h11FF) or c = &h3099 or c = &h309A then special = true
            if isRtlCode(c) then hasRtl = true
            if (c >= &h900 and c <= &hDFF) or (c >= &h1000 and c <= &h109F) or (c >= &h1780 and c <= &h17FF) then indic = true
        end if
    end for
    if special then codes = composeCodes(codes)
    if hasRtl and rtl then codes = shapeArabic(codes)
    if indic and rtl then codes = reorderVowels(codes)
    return { codes: codes, rtl: hasRtl and rtl }
end function

' Single-line text (file names, menus) ready for a Label.
function displayText(text as string, rtl = true as boolean) as string
    if text = "" then return ""
    p = prepareCodes(text, rtl)
    if p.rtl then return codesToUtf8(reorderBidi(p.codes))
    return codesToUtf8(p.codes)
end function

' Split text into pieces a line may break between. Chinese and Japanese have no
' spaces, so every character is its own piece.
function breakPieces(codes as object) as object
    pieces = []
    current = []
    for each c in codes
        if (c >= &h2E80 and c <= &h9FFF) or (c >= &hF900 and c <= &hFAFF) or (c >= &hFF00 and c <= &hFFEF) then
            closing = c = &h3001 or c = &h3002 or c = &hFF0C or c = &hFF01 or c = &hFF1F or c = &h300D or c = &h300F or c = &h30FC
            if current.Count() > 0 and not closing then
                pieces.Push(current)
                current = []
            end if
            current.Push(c)
        else
            if current.Count() > 0 then
                last = current.Peek()
                if last = &h20 or last >= &h2E80 and last < &hAC00 then
                    pieces.Push(current)
                    current = []
                end if
            end if
            current.Push(c)
        end if
    end for
    if current.Count() > 0 then pieces.Push(current)
    return pieces
end function

' Break text into drawable lines no wider than maxWidth. measure(string) gives a width.
function layoutLines(text as string, maxWidth as float, rtl as boolean, measure as function) as object
    lines = []
    for each raw in text.Split(Chr(10))
        p = prepareCodes(raw.Trim(), rtl)
        if p.codes.Count() > 0 then
            rows = [p.codes]
            if measure(codesToUtf8(p.codes)) > maxWidth then rows = wrapCodes(p.codes, maxWidth, measure)
            for each row in rows
                if p.rtl then row = reorderBidi(row)
                lines.Push(codesToUtf8(row))
            end for
        end if
    end for
    return lines
end function

function wrapCodes(codes as object, maxWidth as float, measure as function) as object
    rows = []
    row = []
    for each piece in breakPieces(codes)
        trial = []
        trial.Append(row)
        trial.Append(piece)
        if measure(codesToUtf8(trial)) <= maxWidth then
            row = trial
        else
            if row.Count() > 0 then rows.Push(row)
            row = piece
            ' One very long word (or a language written without spaces).
            while row.Count() > 1 and measure(codesToUtf8(row)) > maxWidth
                keep = row.Count() - 1
                while keep > 1 and measure(codesToUtf8(sliceCodes(row, 0, keep))) > maxWidth
                    keep = keep - 1
                end while
                while keep > 1 and isAttached(row[keep])
                    keep = keep - 1
                end while
                rows.Push(sliceCodes(row, 0, keep))
                row = sliceCodes(row, keep, row.Count())
            end while
        end if
    end for
    if row.Count() > 0 then rows.Push(row)
    for each r in rows
        while r.Count() > 1 and r.Peek() = &h20
            r.Pop()
        end while
    end for
    return rows
end function

' Characters that may not start a line: combining marks, Thai/Lao/Indic vowel signs.
function isAttached(c as integer) as boolean
    if isCombining(c) then return true
    if c >= &hE00 and c <= &hEFF then
        k = c and &h7F
        return (k >= &h30 and k <= &h3C) or (k >= &h45 and k <= &h4E)
    end if
    if c >= &h900 and c <= &hDFF then
        k = c and &h7F
        return k <= 3 or (k >= &h3C and k <= &h4D)
    end if
    return false
end function

function sliceCodes(codes as object, first as integer, past as integer) as object
    out = []
    for i = first to past - 1
        out.Push(codes[i])
    end for
    return out
end function
