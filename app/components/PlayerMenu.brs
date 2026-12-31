' The menu panel. Each page is built by name, so it always shows current values.

sub openMenu()
    m.menuStack = [{ page: "main", focused: 0 }]
    m.menu.visible = true
    m.osd.visible = false
    placeCueLines()
    showMenuPage()
    m.menuList.setFocus(true)
end sub

sub closeMenu()
    m.menu.visible = false
    m.menuStack = []
    m.menuClosed.Mark()
    takeFocus()
    ' The list may take the focus back once it is done with the button press.
    m.focusTimer.control = "start"
end sub

' A hidden list that keeps the focus would swallow the next button presses. Focusing
' the player itself does not take it away, because the list is inside the player.
sub takeFocus()
    if not m.menu.visible and not m.closing then m.remote.setFocus(true)
end sub

sub menuBack()
    m.menuStack.Pop()
    if m.menuStack.Count() = 0 then closeMenu() else showMenuPage()
end sub

sub showMenuPage()
    entry = m.menuStack.Peek()
    page = menuPage(entry.page)
    m.menuTitle.text = page.title
    m.menuItems = page.items
    content = CreateObject("roSGNode", "ContentNode")
    for each item in page.items
        row = content.createChild("ContentNode")
        prefix = ""
        if item.checked <> invalid then
            prefix = "      "
            if item.checked then prefix = Chr(&h2713) + "  "
        end if
        row.title = prefix + displayText(item.title, m.global.rtlFix)
    end for
    m.menuList.content = content
    if entry.focused < page.items.Count() then m.menuList.jumpToItem = entry.focused
end sub

function menuPage(name as string) as object
    items = []
    title = "Options"
    if name = "main" then
        items.Push({ title: "Subtitles: " + subtitleSummary(), page: "subtitles" })
        items.Push({ title: "Audio track", page: "audio" })
        if m.subtitleMode = "file" or m.mkvTask <> invalid then
            items.Push({ title: "Subtitle size: " + m.sizes[m.sizeIndex].name, page: "size" })
        end if
        state = "Off"
        if autoPlay() then state = "On"
        items.Push({ title: "Auto-play next video: " + state, action: "autoPlay" })
    else if name = "subtitles" then
        title = "Subtitles"
        items.Push({ title: "Off", checked: m.subtitleMode = "off" or m.subtitleMode = "auto", action: "none" })
        number = 0
        for each track in embeddedTracks()
            number = number + 1
            items.Push({ title: "In video " + number.ToStr() + ": " + trackLabel(track, track.TrackName, number), checked: m.subtitleMode = "embedded" and m.subtitleTrackName = track.TrackName, action: "embedded", value: track })
        end for
        for each file in m.request.subtitles
            current = m.subtitleFile <> invalid
            if current then current = m.subtitleFile.url = file.url
            items.Push({ title: file.name, checked: current, action: "file", value: file })
        end for
        if items.Count() = 1 then
            if LCase(Left(m.request.candidates[0].url, 4)) = "http" then
                items.Push({ title: "The media server lists no subtitles" })
            else
                items.Push({ title: "No .srt or .ass files in this folder" })
            end if
        end if
    else if name = "audio" then
        title = "Audio track"
        number = 0
        if m.video.availableAudioTracks <> invalid then
            for each track in m.video.availableAudioTracks
                number = number + 1
                items.Push({ title: trackLabel(track, track.Track, number), checked: track.Track = m.video.currentAudioTrack, action: "audio", value: track })
            end for
        end if
        if number = 0 then items.Push({ title: "Only one audio track" })
    else if name = "size" then
        title = "Subtitle size"
        for i = 0 to m.sizes.Count() - 1
            items.Push({ title: m.sizes[i].name, checked: i = m.sizeIndex, action: "size", value: i })
        end for
    end if
    return { title: title, items: items }
end function

function subtitleSummary() as string
    if m.subtitleMode = "file" then return m.subtitleFile.name
    if m.subtitleMode = "embedded" then
        number = 0
        for each track in embeddedTracks()
            number = number + 1
            if track.TrackName = m.subtitleTrackName then return trackLabel(track, track.TrackName, number)
        end for
        return "in video"
    end if
    return "off"
end function

sub onMenuSelected()
    index = m.menuList.itemSelected
    if m.menuStack.Count() = 0 or index < 0 or index >= m.menuItems.Count() then return
    item = m.menuItems[index]
    m.menuStack.Peek().focused = index
    if item.page <> invalid then
        m.menuStack.Push({ page: item.page, focused: 0 })
        showMenuPage()
        return
    end if
    if item.action = invalid then return

    if item.action = "none" then
        m.userChose = true
        useNone()
        closeMenu()
    else if item.action = "embedded" then
        m.userChose = true
        useEmbedded(item.value)
        closeMenu()
    else if item.action = "file" then
        m.userChose = true
        useFile(item.value)
        closeMenu()
    else if item.action = "audio" then
        m.video.audioTrack = item.value.Track
        closeMenu()
    else if item.action = "size" then
        m.sizeIndex = item.value
        saveSetting("subtitleSize", item.value.ToStr())
        applySize()
        redrawCues()
        showMenuPage()
    else if item.action = "autoPlay" then
        value = "on"
        if autoPlay() then value = "off"
        saveSetting("autoPlay", value)
        showMenuPage()
    end if
end sub

' Whether the next video in the folder starts when this one ends.
function autoPlay() as boolean
    return readPlayerSetting("autoPlay", "off") = "on"
end function
