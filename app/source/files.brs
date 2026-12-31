' File names, sorting, USB folders and subtitle matching.

function fileExtension(name as string) as string
    parts = name.Split(".")
    if parts.Count() < 2 then return ""
    return LCase(parts.Peek())
end function

function baseName(name as string) as string
    parts = name.Split(".")
    if parts.Count() > 1 then parts.Pop()
    return parts.Join(".")
end function

function isVideoName(name as string) as boolean
    known = " mkv mp4 m4v mov webm ts m2ts mts mpg mpeg m2v vob avi divx wmv asf flv 3gp ogv m3u8 "
    ext = fileExtension(name)
    return ext <> "" and Instr(1, known, " " + ext + " ") > 0
end function

function isSubtitleExtension(ext as string) as boolean
    return ext = "srt" or ext = "ass" or ext = "ssa"
end function

' Roku's name for a container, or "" to let the player work it out.
function streamFormatFor(ext as string) as string
    formats = { mkv: "mkv", webm: "mkv", mp4: "mp4", m4v: "mp4", mov: "mp4", m3u8: "hls", ts: "ts" }
    if formats.DoesExist(ext) then return formats[ext]
    return ""
end function

' "Episode 2" sorts before "Episode 10".
function naturalKey(name as string) as string
    key = ""
    digits = ""
    for each ch in LCase(name).Split("")
        if ch >= "0" and ch <= "9" then
            digits = digits + ch
        else
            if digits <> "" then key = key + padNumber(digits)
            digits = ""
            key = key + ch
        end if
    end for
    if digits <> "" then key = key + padNumber(digits)
    return key
end function

function padNumber(digits as string) as string
    if Len(digits) >= 10 then return digits
    return Right("0000000000" + digits, 10)
end function

' Folders first, then videos, each in natural order.
sub sortItems(items as object)
    for each item in items
        prefix = "2"
        if item.kind <> "video" then prefix = "1"
        item.sortKey = prefix + naturalKey(item.title)
    end for
    items.SortBy("sortKey")
end sub

' Position of the video after the given one in a folder, or -1 after the last.
function nextVideo(items as object, index as integer) as integer
    for i = index + 1 to items.Count() - 1
        if items[i].kind = "video" then return i
    end for
    return -1
end function

function listUsbDrives(fs as object) as object
    drives = []
    volumes = fs.GetVolumeList()
    if volumes = invalid then return drives
    for each volume in volumes
        if LCase(Left(volume, 3)) = "ext" then
            title = "USB drive"
            info = fs.GetVolumeInfo(volume + "/")
            if info <> invalid and info.label <> invalid and info.label <> "" then title = info.label
            drives.Push({ kind: "drive", id: volume, title: title, badge: "USB", detail: "USB drive (" + volume + ")", path: volume + "/" })
        end if
    end for
    return drives
end function

function listUsbFolder(fs as object, path as string) as object
    items = []
    subtitles = []
    if Right(path, 1) <> "/" then path = path + "/"
    names = fs.GetDirectoryListing(path)
    if names = invalid then return { error: "This folder could not be read. Is the drive still plugged in?" }
    for each name in names
        if Left(name, 1) <> "." and Left(name, 1) <> "$" and name <> "System Volume Information" then
            full = path + name
            ext = fileExtension(name)
            info = fs.Stat(full)
            if info <> invalid and info.type = "directory" then
                items.Push({ kind: "folder", id: full, title: name, badge: "DIR", detail: "", path: full })
            else if isVideoName(name) then
                size = ""
                if info <> invalid and info.size <> invalid then size = sizeText(info.size)
                items.Push({ kind: "video", id: full, title: name, badge: UCase(ext), detail: size, candidates: usbCandidates(full, ext), subtitles: [] })
            else if isSubtitleExtension(ext) then
                subtitles.Push({ name: name, url: full })
            end if
        end if
    end for
    sortItems(items)
    subtitles.SortBy("name", "i")
    return { items: items, subtitles: subtitles }
end function

' Ways to open a file, tried in order until one plays.
function usbCandidates(path as string, ext as string) as object
    list = [{ url: path, format: streamFormatFor(ext) }]
    if list[0].format <> "" then list.Push({ url: path, format: "" })
    ' Names with accents, other scripts, spaces or symbols: also try the escaped form.
    if CreateObject("roRegex", "[^A-Za-z0-9_./:-]", "").IsMatch(path) then
        parts = path.Split("/")
        for i = 1 to parts.Count() - 1
            parts[i] = parts[i].EncodeUriComponent()
        end for
        list.Push({ url: parts.Join("/"), format: "" })
    end if
    return list
end function

function sizeText(bytes as dynamic) as string
    mb = bytes / 1048576
    if mb < 0 then return "" ' over 2 GB on firmware with 32-bit sizes
    if mb < 1024 then return Int(mb + 0.5).ToStr() + " MB"
    tenths = Int(mb / 102.4 + 0.5)
    return (tenths \ 10).ToStr() + "." + (tenths mod 10).ToStr() + " GB"
end function

' The subtitle to load by default: one the server links to this video, then the
' same file name, then the same name plus a language tag ("Movie.en.srt").
' Where both exist, .srt goes before .ass.
function matchSubtitle(video as object, folderSubtitles as object) as object
    if video.subtitles.Count() > 0 then return video.subtitles[0]
    title = LCase(video.title)
    names = [title]
    if isVideoName(title) then names = [baseName(title), title]
    for each wanted in names
        same = []
        for each s in folderSubtitles
            if LCase(baseName(s.name)) = wanted then same.Push(s)
        end for
        if same.Count() > 0 then return preferSrt(same)
    end for
    tagged = []
    for each s in folderSubtitles
        for each wanted in names
            rest = LCase(baseName(s.name))
            if Left(rest, Len(wanted) + 1) = wanted + "." and Len(rest) - Len(wanted) <= 12 then tagged.Push(s)
        end for
    end for
    return preferSrt(tagged)
end function

function preferSrt(list as object) as object
    for each s in list
        if fileExtension(s.name) = "srt" then return s
    end for
    if list.Count() > 0 then return list[0]
    return invalid
end function
