' Opening a video or folder that a deep link names. Whatever is playing goes on until
' the new one has been found.

sub initLinks()
    m.link = invalid ' the link being opened
    m.linkTask = invalid
    m.launching = false ' started by a link that has not been dealt with yet
    m.linkText.font = m.global.fonts.small
    m.linkTimer.observeField("fire", "onLinkFailed")
    m.linkBoxTimer.observeField("fire", "hideLinkBox")
end sub

sub onLink()
    cancelLink()
    m.launching = m.top.link.atLaunch
    m.link = parseLink(m.top.link.contentId)
    if m.link = invalid then
        onLinkFailed()
        return
    end if
    showLinkBox("Opening the video...")
    m.linkTimer.control = "start"
    followLink()
end sub

' A media server has to be discovered first, so this is also called when one is found.
sub followLink()
    if m.link = invalid or m.linkTask <> invalid then return
    server = invalid
    if m.link.serverId <> invalid then
        for each source in m.sources
            if source.kind = "server" and source.id = m.link.serverId then server = source
        end for
        if server = invalid then return
    end if
    m.linkServer = server
    m.linkTask = CreateObject("roSGNode", "BrowseTask")
    m.linkTask.observeField("result", "onLinkOpened")
    m.linkTask.request = { link: m.link, server: server }
    m.linkTask.control = "RUN"
end sub

sub onLinkOpened(event as object)
    if m.linkTask = invalid or not event.getRoSGNode().isSameNode(m.linkTask) then return
    result = event.getData()
    if result.error <> invalid then
        onLinkFailed()
        return
    end if
    endLink()
    hideLinkBox()
    m.resume.visible = false
    m.browse = invalid
    launching = m.launching
    m.launching = false
    if m.player <> invalid then m.player.stop = true
    m.launching = launching
    m.levels = [m.levels[0], { title: result.title, items: result.items, subtitles: result.subtitles, focused: result.focused, loading: false, server: m.linkServer }]
    if result.play then
        item = result.items[result.focused]
        playVideo(item, result.subtitles, savedPosition(videoKey(item)))
    else
        showLevel()
        finishLaunch()
    end if
end sub

sub onLinkFailed()
    endLink()
    showLinkBox("That video could not be found.")
    m.linkBoxTimer.control = "start"
    finishLaunch()
end sub

' The user did something else meanwhile.
sub cancelLink()
    if m.link = invalid then return
    endLink()
    hideLinkBox()
    finishLaunch()
end sub

sub endLink()
    m.linkTimer.control = "stop"
    if m.linkTask <> invalid then m.linkTask.control = "STOP"
    m.link = invalid
    m.linkTask = invalid
end sub

sub finishLaunch()
    if not m.launching then return
    m.launching = false
    m.top.signalBeacon("AppLaunchComplete")
end sub

sub showLinkBox(text as string)
    m.linkBoxTimer.control = "stop"
    m.linkText.text = text
    m.top.appendChild(m.linkBox) ' in front of the player
    m.linkBox.visible = true
end sub

sub hideLinkBox()
    m.linkBox.visible = false
end sub
