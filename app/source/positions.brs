' Where each video was left, newest last, as "key:seconds,key:seconds". Apps can store
' very little on a Roku, so names are shortened to a hash and only the last 200 are kept.

' The same video keeps its key when a drive or server gets another address.
function videoKey(item as object) as string
    name = item.title + "|" + item.detail
    if LCase(Left(item.candidates[0].url, 4)) <> "http" then name = Mid(item.id, Instr(1, item.id, ":") + 1)
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(name)
    digest = CreateObject("roEVPDigest")
    digest.Setup("md5")
    return LCase(Left(digest.Process(bytes), 12))
end function

' Seconds, or 0 if there is nothing to resume.
function savedPosition(key as string) as integer
    for each entry in savedPositions()
        parts = entry.Split(":")
        if parts[0] = key then return Val(parts[1], 10)
    end for
    return 0
end function

' With 0 seconds the video is forgotten.
sub savePosition(key as string, seconds as integer)
    kept = []
    for each entry in savedPositions()
        if entry.Split(":")[0] <> key then kept.Push(entry)
    end for
    if seconds > 0 then kept.Push(key + ":" + seconds.ToStr())
    while kept.Count() > 200
        kept.Shift()
    end while
    section = CreateObject("roRegistrySection", "positions")
    section.Write("list", kept.Join(","))
    section.Flush()
end sub

function savedPositions() as object
    section = CreateObject("roRegistrySection", "positions")
    if not section.Exists("list") then return []
    list = section.Read("list")
    if list = "" then return []
    return list.Split(",")
end function

' What to remember when playback stops at a certain point: nothing at the very start
' or in the last minute.
function positionToSave(seconds as float, length as float) as integer
    if seconds < 30 or (length > 0 and seconds > length - 60) then return 0
    return Int(seconds)
end function

function clockText(seconds as float) as string
    total = Int(seconds)
    text = Right("0" + ((total \ 60) mod 60).ToStr(), 2) + ":" + Right("0" + (total mod 60).ToStr(), 2)
    if total >= 3600 then text = (total \ 3600).ToStr() + ":" + text
    return text
end function
