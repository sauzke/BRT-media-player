' Reads the ASS and SRT subtitle tracks inside a Matroska (.mkv) file, because
' Roku's own subtitle display ignores where on the screen a line belongs.
'
' The file's index says where every subtitle line is, so only those few bytes are
' read. Everything here returns invalid when something is missing or not as
' expected, and the player then leaves the track to Roku.

' --- Reading parts of a file, from USB or over HTTP ---

function openMedia(url as string) as object
    media = { url: url, transfer: invalid }
    if LCase(Left(url, 4)) <> "http" then return media
    media.port = CreateObject("roMessagePort")
    media.transfer = CreateObject("roUrlTransfer")
    media.transfer.SetMessagePort(media.port)
    media.transfer.SetUrl(url)
    ' Without range support every read would fetch the whole video.
    if not media.transfer.AsyncHead() then return invalid
    msg = wait(8000, media.port)
    if type(msg) <> "roUrlEvent" or msg.GetResponseCode() <> 200 then return invalid
    for each header in msg.GetResponseHeadersArray()
        for each name in header
            if LCase(name) = "accept-ranges" and LCase(header[name]) = "bytes" then return media
        end for
    end for
    return invalid
end function

' Offsets go past 2 GB. If the TV cannot reach that far on USB, the read fails or
' brings back the wrong bytes; callers check what they get.
function readMedia(media as object, start as longinteger, length as integer) as object
    bytes = CreateObject("roByteArray")
    if media.transfer = invalid then
        try
            if bytes.ReadFile(media.url, start, length) and bytes.Count() > 0 then return bytes
        catch e
            print "Could not read at "; start; ": "; e.message
        end try
        return invalid
    end if
    last = start + length - 1
    media.transfer.SetHeaders({ "Range": "bytes=" + start.ToStr() + "-" + last.ToStr() })
    if not media.transfer.AsyncGetToFile("tmp:/mkvpart") then return invalid
    msg = wait(8000, media.port)
    if type(msg) <> "roUrlEvent" then
        media.transfer.AsyncCancel()
        return invalid
    end if
    if msg.GetResponseCode() <> 206 or not bytes.ReadFile("tmp:/mkvpart") then return invalid
    return bytes
end function

' --- EBML, the element format Matroska is built from ---

' The element at a position: its id, and where its content starts and ends.
function ebmlAt(bytes as object, at as integer) as object
    count = bytes.Count()
    if at >= count or bytes[at] < 16 then return invalid
    idLength = vintLength(bytes[at])
    if at + idLength >= count then return invalid
    id = 0
    for i = at to at + idLength - 1
        id = id * 256 + bytes[i]
    end for
    at = at + idLength
    if bytes[at] = 0 then return invalid
    sizeLength = vintLength(bytes[at])
    if at + sizeLength > count then return invalid
    size& = vintValue(bytes, at, sizeLength)
    element = { id: id, body: at + sizeLength, size: size& }
    if size& < 2000000000 then
        small% = size&
        element.size = small%
    end if
    return element
end function

function vintLength(first as integer) as integer
    length = 1
    marker = 128
    while marker > first
        marker = marker \ 2
        length = length + 1
    end while
    return length
end function

function vintValue(bytes as object, at as integer, length as integer) as longinteger
    value& = bytes[at] and ((128 \ (2 ^ (length - 1))) - 1)
    for i = at + 1 to at + length - 1
        value& = value& * 256 + bytes[i]
    end for
    return value&
end function

' The elements inside another one.
function ebmlChildren(bytes as object, body as integer, size as longinteger) as object
    list = []
    finish = body + size
    if finish > bytes.Count() then finish = bytes.Count()
    at = body
    while at < finish
        element = ebmlAt(bytes, at)
        if element = invalid or element.body + element.size > finish then exit while
        list.Push(element)
        at = element.body + element.size
    end while
    return list
end function

function ebmlNumber(bytes as object, element as object) as longinteger
    value& = 0
    for i = element.body to element.body + element.size - 1
        value& = value& * 256 + bytes[i]
    end for
    return value&
end function

function ebmlText(bytes as object, body as integer, size as longinteger) as string
    part = CreateObject("roByteArray")
    for i = body to body + size - 1
        if bytes[i] = 0 then exit for
        part.Push(bytes[i])
    end for
    return part.ToAsciiString()
end function

' Read one whole element of the expected kind.
function readElement(media as object, start as longinteger, id as integer, limit as integer) as object
    bytes = readMedia(media, start, 4096)
    if bytes = invalid then return invalid
    element = ebmlAt(bytes, 0)
    if element = invalid or element.id <> id or element.size > limit then return invalid
    if element.body + element.size > bytes.Count() then
        bytes = readMedia(media, start, element.body + element.size)
        if bytes = invalid or element.body + element.size > bytes.Count() then return invalid
    end if
    return { bytes: bytes, body: element.body, size: element.size }
end function

' --- Matroska ---

' Lists the tracks this app can read; otherTextTracks counts those it cannot.
function openMkv(url as string) as object
    media = openMedia(url)
    if media = invalid then return invalid
    head = readMedia(media, 0, 4096)
    if head = invalid then return invalid
    element = ebmlAt(head, 0)
    if element = invalid or element.id <> &h1A45DFA3 then return invalid
    segment = ebmlAt(head, element.body + element.size)
    if segment = invalid or segment.id <> &h18538067 then return invalid

    mkv = { media: media, base: segment.body, scale: 0.001, cuesAt: invalid, tracks: [], otherTextTracks: 0, blockShift: 12, readSize: 2048, done: {} }
    places = {}
    for each child in ebmlChildren(head, segment.body, 4096)
        if child.id = &h114D9B74 then findPlaces(head, child, places)
    end for
    ' The table of contents may continue in a second one.
    if places.more <> invalid then
        more = readElement(media, mkv.base + places.more, &h114D9B74, 65536)
        if more <> invalid then findPlaces(more.bytes, more, places)
    end if
    if places.tracks = invalid or places.cues = invalid then return invalid
    mkv.cuesAt = mkv.base + places.cues

    if places.info <> invalid then
        info = readElement(media, mkv.base + places.info, &h1549A966, 65536)
        if info <> invalid then
            for each child in ebmlChildren(info.bytes, info.body, info.size)
                if child.id = &h2AD7B1 then mkv.scale = ebmlNumber(info.bytes, child) / 1000000000.0
            end for
        end if
    end if
    tracks = readElement(media, mkv.base + places.tracks, &h1654AE6B, 8000000)
    if tracks = invalid then return invalid
    for each entry in ebmlChildren(tracks.bytes, tracks.body, tracks.size)
        if entry.id = &hAE then addTrack(mkv, tracks.bytes, entry)
    end for
    return mkv
end function

sub findPlaces(bytes as object, seekHead as object, places as object)
    names = { "357149030": "info", "374648427": "tracks", "475249515": "cues", "290298740": "more" }
    for each entry in ebmlChildren(bytes, seekHead.body, seekHead.size)
        id = ""
        position = invalid
        for each child in ebmlChildren(bytes, entry.body, entry.size)
            if child.id = &h53AB then id = ebmlNumber(bytes, child).ToStr()
            if child.id = &h53AC then position = ebmlNumber(bytes, child)
        end for
        if names[id] <> invalid and position <> invalid then places[names[id]] = position
    end for
end sub

sub addTrack(mkv as object, bytes as object, entry as object)
    track = { number: 0, kind: 0, codec: "", name: "", language: "eng", header: "", isDefault: true, forced: false, forDeaf: false, compressed: false }
    for each child in ebmlChildren(bytes, entry.body, entry.size)
        if child.id = &hD7 then
            track.number = ebmlNumber(bytes, child)
        else if child.id = &h83 then
            track.kind = ebmlNumber(bytes, child)
        else if child.id = &h86 then
            track.codec = ebmlText(bytes, child.body, child.size)
        else if child.id = &h536E then
            track.name = ebmlText(bytes, child.body, child.size)
        else if child.id = &h22B59C then
            track.language = ebmlText(bytes, child.body, child.size)
        else if child.id = &h88 then
            track.isDefault = ebmlNumber(bytes, child) = 1
        else if child.id = &h55AA then
            track.forced = ebmlNumber(bytes, child) = 1
        else if child.id = &h55AB then
            track.forDeaf = ebmlNumber(bytes, child) = 1
        else if child.id = &h63A2 then
            track.private = child
        else if child.id = &h6D80 then
            track.compressed = true
        end if
    end for
    if track.kind <> 17 then return
    ' Not every file sets the flag.
    if CreateObject("roRegex", "^(forced|signs)\b", "i").IsMatch(track.name) then track.forced = true
    formats = { "S_TEXT/ASS": "ASS", "S_TEXT/SSA": "ASS", "S_TEXT/UTF8": "SRT" }
    track.format = formats[track.codec]
    if track.format <> invalid and not track.compressed then
        if track.private <> invalid then track.header = ebmlText(bytes, track.private.body, track.private.size)
        mkv.tracks.Push(track)
    else if Left(track.codec, 6) = "S_TEXT" then
        mkv.otherTextTracks = mkv.otherTextTracks + 1
    end if
end sub

' The track with only signs and songs that goes with a full one. The full one may lack
' some of them, such as the lyrics of an ending song.
function forcedCompanion(mkv as object, track as object) as object
    if track.forced then return invalid
    for each other in mkv.tracks
        if other.forced and LCase(other.language) = LCase(track.language) then return other
    end for
    return invalid
end function

' Add the extra lines that come while nothing else is shown. The others are nearly
' always there already, worded or timed a little differently.
sub fillGaps(list as object, extras as object)
    own = []
    own.Append(list)
    for each extra in extras
        free = true
        for each cue in own
            if cue.start < extra.finish - 0.3 and cue.finish > extra.start + 0.3 then
                free = false
                exit for
            end if
        end for
        if free then list.Push(extra)
    end for
end sub

' Where and when each line of a track is: [{ number, start, finish, cluster, inside }],
' together with those of a second track if one is given.
' An index has tens of thousands of elements, so this walks the bytes directly
' instead of using ebmlAt.
function readMkvIndex(mkv as object, number as integer, second = -1 as integer) as object
    index = []
    cues = readElement(mkv.media, mkv.cuesAt, &h1C53BB6B, 16000000)
    if cues = invalid then return index
    bytes = cues.bytes
    scale = mkv.scale
    at = cues.body
    finish = at + cues.size
    start = 0.0
    line = invalid
    groupEnd = at
    while at < finish - 1
        id = bytes[at]
        at = at + 1
        ' All ids of interest are one byte long.
        if id < 128 then at = at + vintLength(id) - 1
        size = bytes[at]
        if size >= 128 then
            size = size - 128
            at = at + 1
        else
            if size = 0 then exit while
            length = vintLength(size)
            size = vintValue(bytes, at, length)
            at = at + length
        end if
        if id = &hBB or id = &hB7 then
            ' Go inside. A new position starts with its track number (F7).
            line = invalid
            groupEnd = at + size
        else if at + size > finish then
            exit while
        else if id = &hB3 or id = &hF7 or line <> invalid then
            value& = 0
            for i = at to at + size - 1
                value& = value& * 256 + bytes[i]
            end for
            if id = &hB3 then
                start = value& * scale
            else if id = &hF7 then
                if value& = number or value& = second then
                    line = { number: value&, start: start, finish: start + 10, cluster: invalid, inside: invalid, loaded: false }
                    line.rank = index.Count()
                    index.Push(line)
                else
                    size = groupEnd - at ' another track: skip the rest
                end if
            else if id = &hF1 then
                line.cluster = value&
            else if id = &hF0 then
                line.inside = value&
            else if id = &hB2 then
                line.finish = start + value& * scale
            end if
            at = at + size
        else
            at = at + size
        end if
    end while
    usable = []
    for each line in index
        if line.cluster <> invalid and line.inside <> invalid then usable.Push(line)
    end for
    return usable
end function

' Identifies the place of a line in the file; sorts in file order.
function placeKey(position as longinteger) as string
    return Right("000000000000000" + position.ToStr(), 16)
end function

' The cues stored at one index entry and right after it, or invalid if they could not
' be read. Nothing is returned for an entry that was included before; read entries in
' file order to make use of that.
function readMkvLine(mkv as object, track as object, script as object, line as object) as object
    if mkv.done.DoesExist(placeKey(line.cluster + line.inside)) then return []
    cluster = mkv.base + line.cluster
    cues = readBlocks(mkv, track, script, line, cluster + mkv.blockShift + line.inside)
    if cues <> invalid then return cues
    ' Positions count from the end of the cluster's own header, whose length is
    ' nearly always the same. Look it up when the guess was wrong.
    head = readMedia(mkv.media, cluster, 16)
    if head = invalid then return invalid
    element = ebmlAt(head, 0)
    if element = invalid or element.id <> &h1F43B675 then return invalid
    if element.body = mkv.blockShift then return invalid
    mkv.blockShift = element.body
    return readBlocks(mkv, track, script, line, cluster + mkv.blockShift + line.inside)
end function

function readBlocks(mkv as object, track as object, script as object, line as object, start as longinteger) as object
    bytes = readMedia(mkv.media, start, mkv.readSize)
    if bytes = invalid then return invalid
    first = ebmlAt(bytes, 0)
    if first = invalid or first.id <> &hA0 or first.size > 1000000 then return invalid
    if first.body + first.size > bytes.Count() then
        bytes = readMedia(mkv.media, start, first.body + first.size)
        if bytes = invalid or first.body + first.size > bytes.Count() then return invalid
    end if
    cues = []
    firstTime = invalid
    ' Lines that start together are stored side by side but may share an index entry.
    groupAt = 0
    count = 0
    for each group in ebmlChildren(bytes, 0, bytes.Count())
        position& = line.cluster + line.inside + groupAt
        groupAt = group.body + group.size
        if group.id = &hA0 then
            block = invalid
            duration = invalid
            for each child in ebmlChildren(bytes, group.body, group.size)
                if child.id = &hA1 then block = child
                if child.id = &h9B then duration = ebmlNumber(bytes, child) * mkv.scale
            end for
            if block <> invalid then
                numberLength = vintLength(bytes[block.body])
                own = vintValue(bytes, block.body, numberLength) = track.number
                at = block.body + numberLength
                time = bytes[at] * 256 + bytes[at + 1]
                if time > 32767 then time = time - 65536
                if firstTime = invalid then
                    if not own then return invalid
                    firstTime = time
                end if
                if own then
                    count = count + 1
                    mkv.done[placeKey(position&)] = true
                    begin = line.start + (time - firstTime) * mkv.scale
                    finish = line.finish
                    if duration <> invalid then finish = begin + duration
                    cue = blockCue(ebmlText(bytes, at + 3, block.size - numberLength - 3), track, script, line.rank)
                    if cue <> invalid then
                        cue.start = begin
                        cue.finish = finish
                        cue.id = cue.id + "-" + begin.ToStr()
                        cues.Push(cue)
                    end if
                end if
            end if
        end if
    end for
    if firstTime = invalid then return invalid
    ' Read more at once where lines are packed closely.
    if count > 6 then mkv.readSize = 16384 else mkv.readSize = 2048
    return cues
end function

' The id tells lines apart that are found more than once.
function blockCue(raw as string, track as object, script as object, rank as integer) as object
    if track.format = "SRT" then
        text = cleanSubtitle(raw.Replace(Chr(13), ""))
        return { text: text, place: assPlace(raw, 2, 384, 288), rank: rank, id: text }
    end if
    ' ReadOrder, Layer, Style, Name, MarginL, MarginR, MarginV, Effect, Text
    fields = raw.Split(",")
    if fields.Count() < 9 then return invalid
    content = assContent(fields, 8, fields[2], script)
    return { text: content.text, place: content.place, piece: content.piece, rank: Val(fields[0], 10), id: fields[0] }
end function
