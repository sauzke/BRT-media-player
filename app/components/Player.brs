sub init()
    for each id in ["video", "measure", "cueLines", "osd", "title", "bar", "status", "keys", "center", "noticeBox", "notice", "menu", "menuTitle", "menuList", "osdTimer", "noticeTimer", "holdTimer", "scanTimer", "seekTimer", "trackTimer", "remote", "focusTimer"]
        m[id] = m.top.findNode(id)
    end for
    fonts = m.global.fonts
    m.title.font = fonts.row
    m.status.font = fonts.small
    m.keys.font = fonts.small
    m.center.font = fonts.row
    m.notice.font = fonts.small
    m.menuTitle.font = fonts.row
    m.menuList.font = fonts.small
    m.menuList.focusedFont = fonts.small

    m.video.observeField("state", "onState")
    m.video.observeField("position", "onPosition")
    m.video.observeField("availableSubtitleTracks", "onTracks")
    m.menuList.observeField("itemSelected", "onMenuSelected")
    m.osdTimer.observeField("fire", "hideOsd")
    m.noticeTimer.observeField("fire", "hideNotice")
    m.holdTimer.observeField("fire", "onSeekHeld")
    m.scanTimer.observeField("fire", "onScan")
    m.seekTimer.observeField("fire", "commitSeek")
    m.trackTimer.observeField("fire", "onTracksSettled")
    m.focusTimer.observeField("fire", "takeFocus")

    m.attempt = 0
    m.failed = false
    m.started = false
    m.closing = false
    m.seekTarget = -1.0
    m.seekStep = 0
    m.scanStep = 0.0 ' seconds moved per tick; negative is rewind, 0 is not scanning
    m.resumeAfterSeek = false
    m.resumeAt = 0 ' where to start, until playback has got there
    m.resumeSought = false
    m.place = 0.0 ' last known position
    m.sinceSaved = CreateObject("roTimespan")
    m.keysHint = m.keys.text
    m.menuStack = []
    m.menuClosed = CreateObject("roTimespan")
    initSubtitles()
end sub

sub onRequest()
    m.request = m.top.request
    m.title.text = displayText(m.request.title, m.global.rtlFix)
    if m.request.startAt <> invalid then m.resumeAt = m.request.startAt
    playAttempt()
end sub

sub playAttempt()
    candidate = m.request.candidates[m.attempt]
    content = CreateObject("roSGNode", "ContentNode")
    content.url = candidate.url
    content.title = m.request.title
    if candidate.format <> "" then content.streamFormat = candidate.format
    if m.resumeAt > 0 then content.playStart = m.resumeAt
    m.center.text = "Loading..."
    m.video.content = content
    m.video.control = "play"
end sub

sub onState()
    if m.closing then return
    state = m.video.state
    if state = "playing" then
        m.center.text = ""
        if not m.started then
            m.started = true
            m.top.playing = true
            showOsd()
            ' Embedded tracks are only known once playback starts.
            m.trackTimer.control = "start"
            findMkvTracks()
        end if
        updateOsd()
    else if state = "paused" then
        showOsd()
    else if state = "buffering" then
        m.center.text = "Loading..."
    else if state = "error" then
        m.attempt = m.attempt + 1
        if not m.started and m.attempt < m.request.candidates.Count() then
            m.video.control = "stop"
            playAttempt()
        else
            showFailure()
        end if
    else if state = "finished" then
        m.top.playNext = autoPlay()
        m.place = 0.0
        closePlayer()
    end if
end sub

sub showFailure()
    m.failed = true
    endScan()
    reason = "This TV cannot play this video."
    if m.started then reason = "Playback stopped because of an error."
    reason = reason + Chr(10) + Chr(10) + "Its video or audio format may not be supported by Roku. MKV and MP4 files with H.264 or H.265 video and AAC or AC3 audio work best."
    if m.video.errorMsg <> invalid and m.video.errorMsg <> "" then reason = reason + Chr(10) + Chr(10) + "Player message: " + m.video.errorMsg
    m.center.text = reason + Chr(10) + Chr(10) + "Press Back to return."
end sub

sub closePlayer()
    if m.closing then return
    m.closing = true
    endScan()
    stopMkvTasks()
    m.video.control = "stop"
    restoreCaptionMode()
    savePlace()
    m.top.closed = true
end sub

sub savePlace()
    ' Until the video has reached its starting point, the old place is still right.
    if not m.started or m.resumeAt > 0 then return
    savePosition(m.request.key, positionToSave(m.place, m.video.duration))
    m.sinceSaved.Mark()
end sub

sub onPosition()
    if m.video.state = "playing" then
        if m.resumeAt > 0 then
            if m.video.position >= m.resumeAt - 15 then
                m.resumeAt = 0
            else if not m.resumeSought then
                ' The TV did not start there by itself.
                m.resumeSought = true
                m.video.seek = m.resumeAt
            end if
        end if
        m.place = m.video.position
        ' The Home button ends the app without warning, so save now and then.
        if m.sinceSaved.TotalSeconds() >= 30 then savePlace()
    end if
    if m.mkvTask <> invalid and Abs(m.video.position - m.mkvTask.position) > 1 then m.mkvTask.position = m.video.position
    showCue()
    if m.osd.visible then updateOsd()
end sub

' --- On-screen controls ---

sub showOsd()
    updateOsd()
    m.osd.visible = true
    placeCueLines()
    m.osdTimer.control = "stop"
    m.osdTimer.control = "start"
end sub

sub hideOsd()
    if m.video.state = "paused" or m.seekTarget >= 0 then return
    m.osd.visible = false
    placeCueLines()
end sub

sub updateOsd()
    current = m.video.position
    if m.seekTarget >= 0 then current = m.seekTarget
    length = m.video.duration
    text = clockText(current)
    if length > 0 then
        text = text + " / " + clockText(length)
        fraction = current / length
        if fraction > 1 then fraction = 1
        m.bar.width = 1728 * fraction
    end if
    if m.scanStep > 0 then
        text = text + "     Fast forward"
    else if m.scanStep < 0 then
        text = text + "     Rewind"
    else if m.video.state = "paused" then
        text = text + "     Paused"
    end if
    m.status.text = text
    if m.scanStep <> 0 then m.keys.text = "Play: play from here     Back: cancel" else m.keys.text = m.keysHint
end sub

sub showNotice(text as string)
    m.notice.text = text
    m.noticeBox.visible = true
    m.noticeTimer.control = "stop"
    m.noticeTimer.control = "start"
end sub

sub hideNotice()
    m.noticeBox.visible = false
end sub

sub togglePause()
    if m.video.state = "paused" then
        m.video.control = "resume"
    else if m.video.state = "playing" then
        m.video.control = "pause"
    end if
    showOsd()
end sub

' --- Seeking: presses add up, and the jump happens once the button is released ---

sub beginSeek(seconds as integer)
    if m.video.duration <= 0 then return
    endScan()
    m.seekTimer.control = "stop"
    m.seekStep = seconds
    if m.seekTarget < 0 then m.seekTarget = m.video.position
    moveSeek(m.seekStep)
    m.holdTimer.control = "start"
end sub

sub onSeekHeld()
    ' The longer the button is held, the faster it moves.
    if Abs(m.seekStep) < 120 then m.seekStep = Int(m.seekStep * 1.25)
    moveSeek(m.seekStep)
end sub

sub moveSeek(seconds as float)
    target = m.seekTarget + seconds
    if target > m.video.duration - 2 then target = m.video.duration - 2
    if target < 0 then target = 0
    m.seekTarget = target
    showOsd()
end sub

sub endSeek()
    m.holdTimer.control = "stop"
    if m.seekTarget < 0 or m.scanStep <> 0 then return
    m.seekTimer.control = "stop"
    m.seekTimer.control = "start"
end sub

sub commitSeek()
    if m.seekTarget < 0 then return
    endScan()
    m.video.seek = m.seekTarget
    m.place = m.seekTarget
    m.resumeAt = 0
    m.seekTarget = -1.0
    resumeIfHeld()
    showOsd()
end sub

' --- Scanning: rewind and fast forward keep going until stopped. The picture is
' held meanwhile, and playback continues from wherever the scan ends. ---

sub toggleScan(direction as integer)
    if m.video.duration <= 0 then return
    if m.scanStep * direction > 0 then
        commitSeek()
        return
    end if
    m.holdTimer.control = "stop"
    m.seekTimer.control = "stop"
    if m.seekTarget < 0 then m.seekTarget = m.video.position
    m.scanStep = 5.0 * direction
    m.resumeAfterSeek = true
    m.video.control = "pause"
    m.scanTimer.control = "start"
    showOsd()
end sub

sub onScan()
    if m.scanStep = 0 then return
    moveSeek(m.scanStep)
    ' Start gently (about 17x) and speed up to 120x over 15 seconds.
    if Abs(m.scanStep) < 36 then m.scanStep = m.scanStep * 1.04
    ' At the end it waits, so that overshooting does not close the video.
    if m.scanStep < 0 and m.seekTarget <= 0 then commitSeek()
end sub

sub endScan()
    m.scanTimer.control = "stop"
    m.scanStep = 0.0
end sub

sub cancelScan()
    endScan()
    m.seekTarget = -1.0
    resumeIfHeld()
    showOsd()
end sub

sub resumeIfHeld()
    if m.resumeAfterSeek then m.video.control = "resume"
    m.resumeAfterSeek = false
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then
        if key = "left" or key = "right" then endSeek()
        return true
    end if
    if m.menu.visible then
        if key = "back" or key = "left" then menuBack()
        if key = "options" then closeMenu()
        return true
    end if
    if key = "back" then
        if m.scanStep <> 0 then
            cancelScan()
        else if m.osd.visible and m.started and not m.failed and m.video.state = "playing" and m.seekTarget < 0 then
            m.osd.visible = false
            placeCueLines()
        else
            closePlayer()
        end if
        return true
    end if
    if m.failed or not m.started then return true

    if key = "OK" and m.menuClosed.TotalMilliseconds() < 300 then
        ' The press that chose a menu entry; not meant for the player.
    else if key = "OK" or key = "play" then
        if m.seekTarget >= 0 then commitSeek() else togglePause()
    else if key = "left" then
        beginSeek(-10)
    else if key = "right" then
        beginSeek(10)
    else if key = "rewind" then
        toggleScan(-1)
    else if key = "fastforward" then
        toggleScan(1)
    else if key = "replay" then
        beginSeek(-10)
        endSeek()
    else if key = "down" or key = "options" then
        if m.scanStep <> 0 then commitSeek()
        openMenu()
    else if key = "up" then
        showOsd()
    end if
    return true
end function
