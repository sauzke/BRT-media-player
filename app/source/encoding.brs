' Turns subtitle bytes of unknown encoding into a UTF-8 string.

function decodeSubtitleBytes(bytes as object, encoding = "auto" as string) as object
    if encoding = "auto" then encoding = detectEncoding(bytes)
    if encoding = "utf-8" then
        text = bytes.ToAsciiString()
    else if encoding = "utf-16le" or encoding = "utf-16be" then
        text = decodeUtf16(bytes, encoding = "utf-16be")
    else if encoding = "cp936" or encoding = "cp950" or encoding = "cp932" or encoding = "cp949" then
        text = decodeDoubleByte(bytes, encoding)
    else
        text = decodeSingleByte(bytes, encoding)
    end if
    return { text: text, encoding: encoding }
end function

function encodingData() as object
    if m.encodingData = invalid then m.encodingData = ParseJson(ReadAsciiFile("pkg:/data/encodings.json"))
    return m.encodingData
end function

function detectEncoding(bytes as object) as string
    n = bytes.Count()
    if n >= 3 and bytes[0] = &hEF and bytes[1] = &hBB and bytes[2] = &hBF then return "utf-8"
    if n >= 2 and bytes[0] = &hFF and bytes[1] = &hFE then return "utf-16le"
    if n >= 2 and bytes[0] = &hFE and bytes[1] = &hFF then return "utf-16be"

    ' UTF-16 without a marker: digits and line breaks leave many zero bytes.
    zeros = [0, 0]
    limit = n
    if limit > 400 then limit = 400
    for i = 0 to limit - 1
        if bytes[i] = 0 then zeros[i mod 2] = zeros[i mod 2] + 1
    end for
    if zeros[1] > limit / 10 and zeros[1] > zeros[0] then return "utf-16le"
    if zeros[0] > limit / 10 then return "utf-16be"

    if isUtf8(bytes) then return "utf-8"
    return detectLegacy(bytes)
end function

function isUtf8(bytes as object) as boolean
    follow = 0
    for each b in bytes
        if follow > 0 then
            if (b and &hC0) <> &h80 then return false
            follow = follow - 1
        else if b >= &h80 then
            if b >= &hC2 and b < &hE0 then
                follow = 1
            else if b >= &hE0 and b < &hF0 then
                follow = 2
            else if b >= &hF0 and b < &hF5 then
                follow = 3
            else
                return false
            end if
        end if
    end for
    return true
end function

' Old 8-bit files carry no label, so compare the byte statistics with known languages.
function detectLegacy(bytes as object) as string
    ' Only the first part of a file is needed.
    sample = []
    high = 0
    adjacent = 0
    prevHigh = false
    counts = CreateObject("roArray", 128, false)
    for i = 0 to 127
        counts[i] = 0
    end for
    for each b in bytes
        sample.Push(b)
        if b >= &h80 then
            high = high + 1
            counts[b - &h80] = counts[b - &h80] + 1
            if prevHigh then adjacent = adjacent + 1
            prevHigh = true
            if high >= 4000 then exit for
        else
            prevHigh = false
        end if
    end for
    if high = 0 then return "utf-8"

    ' Accented Latin letters are scattered; other scripts come in runs.
    latin = adjacent < high * 0.4
    if not latin then
        multi = detectDoubleByte(sample)
        if multi <> "" then return multi
    end if
    best = "cp1252"
    bestCost = 1e9
    for each profile in encodingData().profiles
        if profile.latin = latin then
            cost = 0
            for i = 0 to 127
                if counts[i] > 0 then cost = cost + counts[i] * profile.cost[i]
            end for
            if cost < bestCost then
                bestCost = cost
                best = profile.enc
            end if
        end if
    end for
    return best
end function

function detectDoubleByte(sample as object) as string
    best = ""
    bestScore = 0.8
    for each enc in ["cp949", "cp936", "cp950", "cp932"]
        good = 0 : bad = 0 : total = 0
        i = 0
        n = sample.Count()
        while i < n - 1
            b = sample[i]
            i = i + 1
            if b >= &h80 then
                total = total + 1
                t = sample[i]
                if enc = "cp932" and b >= &hA1 and b <= &hDF then
                    ' half-width katakana: legal but rare
                else if t < &h40 or t = &hFF or b = &h80 or b = &hFF then
                    bad = bad + 1
                else
                    i = i + 1
                    if enc = "cp949" then
                        ok = t >= &hA1 and ((b >= &hB0 and b <= &hC8) or (b >= &hA1 and b <= &hA3))
                    else if enc = "cp936" then
                        ok = t >= &hA1 and ((b >= &hB0 and b <= &hD7) or (b >= &hA1 and b <= &hA3))
                    else if enc = "cp950" then
                        ok = (t < &h7F or t >= &hA1) and b >= &hA1 and b <= &hC6
                    else
                        ok = (b >= &h81 and b <= &h83) or (b >= &h88 and b <= &h97)
                    end if
                    if ok then good = good + 1
                end if
            end if
        end while
        if total > 0 and bad <= total * 0.03 then
            score = good / total
            ' Korean uses a subset of the Chinese range, so it wins near-ties.
            if enc = "cp949" then score = score + 0.04
            if score > bestScore then
                bestScore = score
                best = enc
            end if
        end if
    end for
    return best
end function

function decodeUtf16(bytes as object, bigEndian as boolean) as string
    out = CreateObject("roByteArray")
    hi = 1 : lo = 0
    if bigEndian then
        hi = 0 : lo = 1
    end if
    lead = 0
    for i = 0 to bytes.Count() - 2 step 2
        c = bytes[i + hi] * 256 + bytes[i + lo]
        if c >= &hD800 and c < &hDC00 then
            lead = c
        else if c >= &hDC00 and c < &hE000 then
            pushUtf8(out, &h10000 + (lead - &hD800) * 1024 + (c - &hDC00))
        else if c > 0 then
            pushUtf8(out, c)
        end if
    end for
    return out.ToAsciiString()
end function

function decodeSingleByte(bytes as object, encoding as string) as string
    offset = 0
    for each name in encodingData().single
        if name = encoding then exit for
        offset = offset + 256
    end for
    table = CreateObject("roByteArray")
    table.ReadFile("pkg:/data/single.bin")
    if offset >= table.Count() then offset = 0
    out = CreateObject("roByteArray")
    for each b in bytes
        if b < &h80 then
            if b > 0 then out.Push(b)
        else
            cell = offset + (b - &h80) * 2
            pushUtf8(out, table[cell] * 256 + table[cell + 1])
        end if
    end for
    return out.ToAsciiString()
end function

function decodeDoubleByte(bytes as object, encoding as string) as string
    table = CreateObject("roByteArray")
    table.ReadFile("pkg:/data/" + encoding + ".bin")
    out = CreateObject("roByteArray")
    i = 0
    n = bytes.Count()
    while i < n
        b = bytes[i]
        i = i + 1
        if b < &h80 then
            if b > 0 then out.Push(b)
        else if encoding = "cp932" and b >= &hA1 and b <= &hDF then
            pushUtf8(out, &hFF61 + b - &hA1)
        else if b > &h80 and b < &hFF and i < n then
            t = bytes[i]
            if t >= &h40 and t < &hFF then
                cell = ((b - &h81) * 191 + t - &h40) * 2
                pushUtf8(out, table[cell] * 256 + table[cell + 1])
                i = i + 1
            else
                pushUtf8(out, &hFFFD)
            end if
        end if
    end while
    return out.ToAsciiString()
end function
