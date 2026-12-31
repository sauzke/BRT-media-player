sub init()
    m.top.backgroundColor = "0x10141CFF"
    m.top.backgroundUri = ""
    m.global.addFields({ fonts: {}, rtlFix: true })
    m.global.fonts = {
        heading: appFont(52), row: appFont(34), small: appFont(28), badge: appFont(24)
    }
    for each id in ["heading", "trail", "list", "message", "fullName", "hint", "browser", "resume", "resumeTitle", "resumeList", "linkBox", "linkText", "linkTimer", "linkBoxTimer"]
        m[id] = m.top.findNode(id)
    end for
    m.heading.font = m.global.fonts.heading
    m.trail.font = m.global.fonts.small
    m.message.font = m.global.fonts.row
    m.fullName.font = m.global.fonts.small
    m.hint.font = m.global.fonts.small
    m.resumeTitle.font = m.global.fonts.row
    m.resumeList.font = m.global.fonts.row
    m.resumeList.focusedFont = m.global.fonts.row
    m.resumeList.observeField("itemSelected", "onResumeChosen")

    m.levels = [{ title: "BRT Media Player", items: [], subtitles: [], focused: 0, loading: true }]
    m.sources = []
    m.list.observeField("itemSelected", "onSelected")
    m.list.observeField("itemFocused", "onFocused")

    initLinks()
    m.discovery = CreateObject("roSGNode", "DiscoveryTask")
    m.discovery.observeField("sources", "onSources")
    m.discovery.control = "RUN"
    showLevel()
end sub

function appFont(size as integer) as object
    font = CreateObject("roSGNode", "Font")
    font.uri = "pkg:/fonts/MediaSans.ttf"
    font.size = size
    return font
end function

sub onSources()
    m.sources = m.discovery.sources
    root = m.levels[0]
    chosen = ""
    if root.items.Count() > root.focused then chosen = root.items[root.focused].id
    root.items = m.sources
    root.loading = false
    root.focused = 0
    for i = 0 to root.items.Count() - 1
        if root.items[i].id = chosen then root.focused = i
    end for
    if m.levels.Count() = 1 then showLevel()
    followLink()
end sub

sub showLevel()
    level = m.levels.Peek()
    m.heading.text = displayText(level.title, m.global.rtlFix)
    names = []
    for i = 0 to m.levels.Count() - 2
        names.Push(displayText(m.levels[i].title, m.global.rtlFix))
    end for
    m.trail.text = names.Join("  /  ")

    content = CreateObject("roSGNode", "ContentNode")
    rows = []
    for each item in level.items
        rows.Push({ title: displayText(item.title, m.global.rtlFix), shortDescriptionLine1: item.badge, shortDescriptionLine2: item.detail })
    end for
    content.update({ children: rows }, true)
    m.list.content = content

    m.message.text = ""
    if m.levels.Count() = 1 then
        m.hint.text = "OK: open     *: search again"
        if level.items.Count() = 0 then m.message.text = "Looking for USB drives and media servers..." + Chr(10) + Chr(10) + "Plug a USB drive into the TV, or start a DLNA server on the same home network."
    else
        m.hint.text = "OK: open or play     Back: previous folder"
        if level.loading then
            m.message.text = "Loading..."
        else if level.error <> invalid then
            m.message.text = level.error
        else if level.items.Count() = 0 then
            m.message.text = "There are no videos in this folder."
        end if
    end if
    m.list.visible = level.items.Count() > 0
    m.fullName.text = ""
    if level.items.Count() > 0 then
        m.list.jumpToItem = level.focused
        showFullName(level.focused)
    end if
    if m.player = invalid then
        if m.list.visible then m.list.setFocus(true) else m.browser.setFocus(true)
    end if
end sub

sub onFocused()
    level = m.levels.Peek()
    index = m.list.itemFocused
    if index >= 0 and index < level.items.Count() then
        level.focused = index
        showFullName(index)
    end if
end sub

sub showFullName(index as integer)
    ' Long names are cut off in the row, so repeat the focused one in full width.
    m.fullName.text = displayText(m.levels.Peek().items[index].title, m.global.rtlFix)
end sub

sub onSelected()
    level = m.levels.Peek()
    index = m.list.itemSelected
    if index < 0 or index >= level.items.Count() then return
    level.focused = index
    item = level.items[index]
    cancelLink()
    if item.kind = "video" then
        m.resumeAt = savedPosition(videoKey(item))
        if m.resumeAt > 0 then askResume(item) else playVideo(item, level.subtitles, 0)
    else
        openFolder(item, level)
    end if
end sub

sub openFolder(item as object, parent as object)
    server = parent.server
    if item.kind = "server" then server = item
    m.levels.Push({ title: item.title, items: [], subtitles: [], focused: 0, loading: true, server: server })
    showLevel()

    request = { path: item.path }
    if server <> invalid then request = { server: server, objectId: item.objectId }
    m.browse = CreateObject("roSGNode", "BrowseTask")
    m.browse.observeField("result", "onBrowsed")
    m.browse.request = request
    m.browse.control = "RUN"
end sub

sub onBrowsed(event as object)
    ' Ignore a reply for a folder the user already left.
    if m.browse = invalid or not event.getRoSGNode().isSameNode(m.browse) then return
    result = event.getData()
    m.browse = invalid
    level = m.levels.Peek()
    level.loading = false
    if result.error <> invalid then
        level.error = result.error
    else
        level.items = result.items
        level.subtitles = result.subtitles
    end if
    showLevel()
end sub

sub askResume(item as object)
    m.resumeTitle.text = displayText(item.title, m.global.rtlFix)
    content = CreateObject("roSGNode", "ContentNode")
    content.update({ children: [{ title: "Resume from " + clockText(m.resumeAt) }, { title: "Start from the beginning" }] }, true)
    m.resumeList.content = content
    m.resumeList.jumpToItem = 0
    m.resume.visible = true
    m.resumeList.setFocus(true)
end sub

sub onResumeChosen()
    if not m.resume.visible then return
    m.resume.visible = false
    level = m.levels.Peek()
    startAt = 0
    if m.resumeList.itemSelected = 0 then startAt = m.resumeAt
    playVideo(level.items[level.focused], level.subtitles, startAt)
end sub

sub playVideo(item as object, folderSubtitles as object, startAt as integer)
    m.player = CreateObject("roSGNode", "Player")
    m.player.observeField("closed", "onPlayerClosed")
    m.player.observeField("playing", "finishLaunch")
    print "Deep link: contentId="; linkFor(item, m.levels.Peek().server).EncodeUriComponent()
    m.top.appendChild(m.player)
    m.browser.visible = false
    m.player.setFocus(true)
    m.player.request = {
        title: item.title, candidates: item.candidates, subtitles: folderSubtitles
        defaultSubtitle: matchSubtitle(item, folderSubtitles)
        key: videoKey(item), startAt: startAt
    }
end sub

sub onPlayerClosed()
    if m.player = invalid then return
    playNext = m.player.playNext
    m.top.removeChild(m.player)
    m.player = invalid
    finishLaunch()
    if playNext then
        level = m.levels.Peek()
        index = nextVideo(level.items, level.focused)
        if index >= 0 then
            level.focused = index
            playVideo(level.items[index], level.subtitles, 0)
            return
        end if
    end if
    m.browser.visible = true
    showLevel()
end sub

' The TV is running out of memory.
sub onFreeMemory()
    if m.player <> invalid then m.player.freeMemory = true
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press or m.player <> invalid then return false
    if m.resume.visible then
        if key = "back" then
            m.resume.visible = false
            m.list.setFocus(true)
        end if
        return true
    end if
    if key = "back" then
        cancelLink()
        if m.levels.Count() = 1 then return false
        m.browse = invalid
        m.levels.Pop()
        showLevel()
        return true
    else if key = "options" and m.levels.Count() = 1 then
        m.discovery.rescan = true
        return true
    end if
    return false
end function
