sub init()
    m.top.functionName = "readTracks"
end sub

sub readTracks()
    request = m.top.request
    mkv = openMkv(request.url)
    if request.track = invalid then
        listTracks(mkv)
        return
    end if
    if mkv <> invalid then
        for each track in mkv.tracks
            if track.number = request.track then followTrack(mkv, track)
        end for
    end if
    ' Only reached when the track could not be read.
    m.top.result = { error: true }
end sub

sub listTracks(mkv as object)
    found = []
    complete = false
    if mkv <> invalid then
        for each track in mkv.tracks
            found.Push({ mkvNumber: track.number, TrackName: "mkv-" + track.number.ToStr(), Language: track.language, Description: track.name, format: track.format, isDefault: track.isDefault, forced: track.forced, forDeaf: track.forDeaf })
        end for
        complete = found.Count() > 0 and mkv.otherTextTracks = 0
    end if
    m.top.result = { tracks: found, complete: complete }
end sub

' Keep the lines around the playback position loaded until the player stops this task.
sub followTrack(mkv as object, track as object)
    script = scriptOf(track)
    companionScript = invalid
    companion = forcedCompanion(mkv, track)
    if companion = invalid then
        index = readMkvIndex(mkv, track.number)
    else
        index = readMkvIndex(mkv, track.number, companion.number)
        companionScript = scriptOf(companion)
    end if
    hasLines = false
    for each line in index
        if line.number = track.number then hasLines = true
    end for
    if not hasLines then return

    loader = { mkv: mkv, track: track, script: script, companion: companion, companionScript: companionScript, cues: {}, extras: {}, failures: 0 }
    ' By id, so that nothing is added twice.
    loader.cues.SetModeCaseSensitive()
    loader.extras.SetModeCaseSensitive()
    loadedTo = -1.0
    windowStart = 0.0
    ahead = 300
    while true
        if m.top.freeMemory then
            m.top.freeMemory = false
            forgetLines(loader, index)
            ahead = 150
            loadedTo = -1.0
        end if
        now = m.top.position
        if now < windowStart or now > loadedTo - 120 then
            windowStart = now - 60
            loadedTo = now + ahead
            ' What is needed right away comes first.
            for each part in [[now, now + 10], [now - 30, now + 60], [windowStart, now + 150], [windowStart, loadedTo]]
                if not loadLines(loader, index, part[0], part[1], now) then exit for
                publish(loader, windowStart, loadedTo)
            end for
            if loader.failures > 0 and loader.cues.Count() = 0 then return
            ' The user skipped elsewhere: start over from there.
            if Abs(m.top.position - now) > 60 then loadedTo = -1.0
        end if
        sleep(250)
    end while
end sub

sub forgetLines(loader as object, index as object)
    loader.cues.Clear()
    loader.extras.Clear()
    loader.mkv.done.Clear()
    for each line in index
        line.loaded = false
    end for
end sub

' Load what is shown between two times. False if it was not finished.
function loadLines(loader as object, index as object, first as float, last as float, now as float) as boolean
    batch = []
    for each line in index
        if line.start >= last then exit for
        if line.finish > first and not line.loaded then
            if batch.Count() > 0 and line.start > batch[0].start + 5 then
                if not loadBatch(loader, batch) or Abs(m.top.position - now) > 60 then return false
                batch = []
            end if
            line.place = placeKey(line.cluster + line.inside)
            batch.Push(line)
        end if
    end for
    return loadBatch(loader, batch)
end function

' Lines close in time are close in the file, so in file order one read brings many.
function loadBatch(loader as object, batch as object) as boolean
    batch.SortBy("place")
    for each line in batch
        if line.number = loader.track.number then
            target = loader.cues
            found = readMkvLine(loader.mkv, loader.track, loader.script, line)
        else
            target = loader.extras
            found = readMkvLine(loader.mkv, loader.companion, loader.companionScript, line)
            if found = invalid then found = [] ' can be missed
        end if
        line.loaded = true
        if found = invalid then
            loader.failures = loader.failures + 1
            ' A bad start means this file cannot be read this way at all.
            if loader.failures > 2 and loader.cues.Count() = 0 then return false
        else
            for each cue in found
                target[cue.id] = cue
            end for
        end if
    end for
    return true
end function

function scriptOf(track as object) as object
    script = newAssScript()
    for each line in subtitleLines(track.header)
        readAssLine(script, line.Trim())
    end for
    return script
end function

sub publish(loader as object, windowStart as float, windowEnd as float)
    list = cuesWithin(loader.cues, windowStart, windowEnd)
    fillGaps(list, cuesWithin(loader.extras, windowStart, windowEnd))
    sortCues(list)
    m.top.result = { cues: packCues(list) }
end sub

function cuesWithin(cues as object, windowStart as float, windowEnd as float) as object
    list = []
    for each key in cues
        cue = cues[key]
        if cue.finish > windowStart and cue.start < windowEnd then list.Push(cue)
    end for
    return joinLetters(list)
end function
