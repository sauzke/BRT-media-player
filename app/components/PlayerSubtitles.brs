' Subtitles come from one of two places:
'   "embedded"  tracks inside the video. Text tracks in .mkv files are read by
'               MkvTask and drawn here, which keeps lines in their place on the
'               screen; Roku draws the others
'   "file"      an .srt or .ass, drawn here with the app font so every language shows
' m.subtitleMode starts as "auto" and becomes one of these, or "off".

sub initSubtitles()
    m.subtitleMode = "auto"
    m.userChose = false
    m.subtitleFile = invalid
    m.subtitleTrackName = ""
    m.cues = invalid
    m.shownKey = ""
    m.cueBlocks = []
    m.subtitleTask = invalid
    m.tracksSettled = false
    m.mkvTracks = []
    m.onlyMkvTracks = false
    m.mkvSearch = invalid ' the task looking for tracks
    m.mkvTask = invalid ' the task reading the chosen one
    m.captionModeBefore = m.video.globalCaptionMode
    m.sizes = [{ name: "Small", points: 42 }, { name: "Medium", points: 54 }, { name: "Large", points: 68 }, { name: "Extra large", points: 84 }]
    m.sizeIndex = Val(readPlayerSetting("subtitleSize", "1"), 10)
    applySize()
end sub

function readPlayerSetting(name as string, fallback as string) as string
    section = CreateObject("roRegistrySection", "settings")
    if section.Exists(name) then return section.Read(name)
    return fallback
end function

sub saveSetting(name as string, value as string)
    section = CreateObject("roRegistrySection", "settings")
    section.Write(name, value)
    section.Flush()
end sub

sub applySize()
    font = CreateObject("roSGNode", "Font")
    font.uri = "pkg:/fonts/MediaSans.ttf"
    font.size = m.sizes[m.sizeIndex].points
    m.cueFont = font
    m.measure.font = font
end sub

' Tracks inside the video. Broadcast captions (eia608) are left out because Roku
' can announce those channels even when they carry no text.
function embeddedTracks() as object
    tracks = []
    tracks.Append(m.mkvTracks)
    available = m.video.availableSubtitleTracks
    ' Roku's list would only repeat the same tracks.
    if available = invalid or m.onlyMkvTracks then return tracks
    for each track in available
        if track.TrackName <> invalid and LCase(Left(track.TrackName, 6)) <> "eia608" then tracks.Push(track)
    end for
    return tracks
end function

sub onTracksSettled()
    m.tracksSettled = true
    chooseDefaultSubtitles()
end sub

sub onTracks()
    ' Tracks can be announced late; they still win over an automatically loaded file.
    if m.started and not m.userChose and m.subtitleMode <> "embedded" and embeddedTracks().Count() > 0 then chooseDefaultSubtitles()
end sub

sub findMkvTracks()
    ' For USB the first candidate is the plain path; over the network use the
    ' stream that is playing.
    url = m.request.candidates[0].url
    if LCase(Left(url, 4)) = "http" then url = m.request.candidates[m.attempt].url
    m.mkvUrl = url
    m.mkvSearch = CreateObject("roSGNode", "MkvTask")
    m.mkvSearch.observeField("result", "onMkvTracks")
    m.mkvSearch.request = { url: url }
    m.mkvSearch.control = "RUN"
end sub

sub onMkvTracks(event as object)
    if m.closing or m.mkvSearch = invalid then return
    m.mkvSearch = invalid
    result = event.getData()
    m.mkvTracks = result.tracks
    m.onlyMkvTracks = result.complete
    if m.tracksSettled then chooseDefaultSubtitles()
end sub

sub useMkvTrack(track as object)
    m.video.globalCaptionMode = "Off"
    m.mkvTask = CreateObject("roSGNode", "MkvTask")
    m.mkvTask.observeField("result", "onMkvCues")
    m.mkvTask.position = m.video.position
    m.mkvTask.request = { url: m.mkvUrl, track: track.mkvNumber }
    m.mkvTask.control = "RUN"
end sub

sub onMkvCues(event as object)
    if m.mkvTask = invalid or not event.getRoSGNode().isSameNode(m.mkvTask) then return
    result = event.getData()
    if result.error = invalid then
        m.cues = result.cues
        showCue()
        return
    end if
    ' Could not be read here, so let Roku show the tracks in its own way.
    m.mkvTracks = []
    m.onlyMkvTracks = false
    track = preferredTrack(embeddedTracks())
    if track <> invalid then
        useEmbedded(track)
    else
        clearFile()
        m.subtitleMode = "off"
        if m.userChose then showNotice("These subtitles could not be read.") else chooseDefaultSubtitles()
    end if
end sub

' Subtitles read so far are the only thing that keeps growing.
sub onFreeMemory()
    if m.mkvTask <> invalid then m.mkvTask.freeMemory = true
end sub

sub stopMkvTasks()
    if m.mkvTask <> invalid then m.mkvTask.control = "STOP"
    if m.mkvSearch <> invalid then m.mkvSearch.control = "STOP"
    m.mkvTask = invalid
    m.mkvSearch = invalid
end sub

' The TV's own language first, then whatever the file marks as the default. Forced
' tracks hold only signs and songs, so a full one goes before them.
function preferredTrack(tracks as object) as object
    locale = LCase(Left(CreateObject("roDeviceInfo").GetCurrentLocale(), 2))
    best = invalid
    bestScore = -100
    for each track in tracks
        score = 0
        if track.Language <> invalid and languageOf(track.Language).short = locale then score = score + 4
        if track.mkvNumber <> invalid then
            if track.isDefault then score = score + 1
            if track.forced then score = score - 2
            if track.forDeaf then score = score - 1
        end if
        if score > bestScore then
            best = track
            bestScore = score
        end if
    end for
    return best
end function

sub chooseDefaultSubtitles()
    ' Called again when whatever it waits for here is done.
    if m.userChose or m.closing or not m.tracksSettled or m.mkvSearch <> invalid then return
    track = preferredTrack(embeddedTracks())
    if track <> invalid then
        useEmbedded(track)
    else if m.request.defaultSubtitle <> invalid then
        useFile(m.request.defaultSubtitle)
    else
        m.subtitleMode = "off"
    end if
end sub

sub useEmbedded(track as object)
    clearFile()
    m.subtitleMode = "embedded"
    m.subtitleTrackName = track.TrackName
    if track.mkvNumber <> invalid then
        useMkvTrack(track)
        return
    end if
    m.video.subtitleTrack = track.TrackName
    m.video.globalCaptionMode = "On"
end sub

sub useNone()
    clearFile()
    m.subtitleMode = "off"
    m.video.globalCaptionMode = "Off"
end sub

sub useFile(file as object)
    clearFile()
    m.subtitleMode = "file"
    m.subtitleFile = file
    ' Avoid Roku drawing broadcast captions on top of ours.
    m.video.globalCaptionMode = "Off"
    m.subtitleTask = CreateObject("roSGNode", "SubtitleTask")
    m.subtitleTask.observeField("result", "onSubtitlesLoaded")
    m.subtitleTask.request = { url: file.url }
    m.subtitleTask.control = "RUN"
end sub

sub clearFile()
    if m.mkvTask <> invalid then m.mkvTask.control = "STOP"
    m.mkvTask = invalid
    m.cues = invalid
    m.subtitleFile = invalid
    m.subtitleTask = invalid
    showCue()
end sub

sub onSubtitlesLoaded(event as object)
    if m.subtitleTask = invalid or not event.getRoSGNode().isSameNode(m.subtitleTask) then return
    result = event.getData()
    if result.error <> invalid then
        showNotice(result.error)
    else
        m.cues = result.cues
        showNotice(displayText("Subtitles: " + m.subtitleFile.name, m.global.rtlFix))
        showCue()
    end if
    if m.menu.visible and m.menuStack.Peek().page = "main" then showMenuPage()
end sub

sub restoreCaptionMode()
    if m.captionModeBefore <> invalid and m.captionModeBefore <> "" then m.video.globalCaptionMode = m.captionModeBefore
end sub

sub showCue()
    blocks = []
    if m.cues <> invalid then blocks = visibleCues(m.cues, m.video.position + 0.1)
    key = ""
    for each block in blocks
        key = key + block.place + Chr(9) + block.text + Chr(9)
    end for
    if key = m.shownKey then return
    m.shownKey = key
    drawCues(blocks)
end sub

' After a change of size.
sub redrawCues()
    m.shownKey = "-"
    showCue()
end sub

function measureText(text as string) as float
    m.measure.text = text
    return m.measure.boundingRect().width
end function

sub drawCues(blocks as object)
    m.cueLines.removeChildrenIndex(m.cueLines.getChildCount(), 0)
    m.cueBlocks = []
    height = Int(m.sizes[m.sizeIndex].points * 1.36)
    for each block in blocks
        lines = layoutLines(block.text, 1640, m.global.rtlFix, measureText)
        widths = []
        widest = 0
        for each line in lines
            width = measureText(line) + 40
            widths.Push(width)
            if width > widest then widest = width
        end for
        group = m.cueLines.createChild("Group")
        for i = 0 to lines.Count() - 1
            backing = group.createChild("Rectangle")
            backing.color = "0x000000A6"
            backing.width = widths[i]
            backing.height = height
            backing.translation = [(widest - widths[i]) / 2, i * height]
            label = group.createChild("Label")
            label.font = m.cueFont
            label.color = "0xFFFFFFFF"
            label.text = lines[i]
            label.horizAlign = "center"
            label.vertAlign = "center"
            label.width = widest
            label.height = height
            label.translation = [0, i * height]
        end for
        m.cueBlocks.Push({ group: group, place: block.place, width: widest, height: lines.Count() * height })
    end for
    placeCueLines()
end sub

' Put each block in its place, above the on-screen controls and clear of the others.
sub placeCueLines()
    top = 60
    bottom = 1020
    if m.osd.visible then bottom = 850
    placed = []
    for each block in m.cueBlocks
        x = (1920 - block.width) / 2
        y = bottom - block.height
        if block.place = "top" then
            y = top
        else if block.place = "middle" then
            y = (1080 - block.height) / 2
        else if block.place <> "bottom" then
            spot = block.place.Split(",")
            alignment = Val(spot[0], 10) - 1 ' columns 0-2 from the left, rows 0-2 from the bottom
            x = Val(spot[1]) * 1920 - block.width * (alignment mod 3) / 2
            y = Val(spot[2]) * 1080 - block.height * (2 - alignment \ 3) / 2
        end if
        x = clamp(x, 40, 1880 - block.width)
        y = clamp(y, 30, bottom - block.height)
        y = freeRow(placed, x, y, block, bottom)
        block.group.translation = [x, y]
        placed.Push({ x: x, y: y, width: block.width, height: block.height })
    end for
end sub

function clamp(value as float, low as float, high as float) as float
    if value > high then value = high
    if value < low then value = low
    return value
end function

' Move a block toward the middle of the screen until it covers no other.
function freeRow(placed as object, x as float, y as float, block as object, bottom as float) as float
    down = y + block.height / 2 < 540
    wanted = y
    for attempt = 0 to placed.Count()
        hit = invalid
        for each other in placed
            if x < other.x + other.width and other.x < x + block.width and y < other.y + other.height and other.y < y + block.height then hit = other
        end for
        if hit = invalid then return y
        if down then y = hit.y + hit.height + 8 else y = hit.y - block.height - 8
        if y < 0 or y + block.height > bottom then exit for
    end for
    return wanted
end function
