' Deep links: a contentId names one video or folder, so that it can be opened from
' outside the app.
'   usb:/Films/Movie.mkv        a path on any connected drive
'   dlna:<server id>|<item id>  an entry of a media server

function linkFor(item as object, server as object) as string
    if server <> invalid then return "dlna:" + server.id + "|" + item.id
    return "usb:" + Mid(item.id, Instr(1, item.id, ":") + 1)
end function

' What a contentId names: { path } or { serverId, objectId }, or invalid.
function parseLink(contentId as dynamic) as object
    if GetInterface(contentId, "ifString") = invalid then return invalid
    if LCase(Left(contentId, 5)) = "usb:/" and Len(contentId) > 5 then return { path: Mid(contentId, 5) }
    if LCase(Left(contentId, 5)) <> "dlna:" then return invalid
    rest = Mid(contentId, 6)
    bar = Instr(1, rest, "|")
    if bar < 2 or bar = Len(rest) then return invalid
    return { serverId: Left(rest, bar - 1), objectId: Mid(rest, bar + 1) }
end function

' The folder a link leads to: { title, items, subtitles, focused, play }, or { error }.
' play says whether the focused entry is a video to start.
function openLink(link as object, server as object) as object
    if server = invalid then return openUsbLink(CreateObject("roFileSystem"), link.path)
    return openServerLink(server, link.objectId)
end function

function openUsbLink(fs as object, path as string) as object
    if Right(path, 1) = "/" then path = Left(path, Len(path) - 1)
    names = path.Split("/")
    name = names.Pop()
    parent = names.Join("/") + "/"
    for each drive in listUsbDrives(fs)
        folder = listUsbFolder(fs, drive.id + parent)
        if folder.error = invalid then
            index = indexOfId(folder.items, drive.id + parent + name)
            if index >= 0 then
                if folder.items[index].kind <> "video" then
                    folder = listUsbFolder(fs, drive.id + parent + name)
                    if folder.error <> invalid then return folder
                    return linkedFolder(name, folder, -1)
                end if
                title = drive.title
                if names.Count() > 1 then title = names.Peek()
                return linkedFolder(title, folder, index)
            end if
        end if
    end for
    return { error: "not found" }
end function

function openServerLink(server as object, objectId as string) as object
    page = browsePage(server, objectId, "BrowseMetadata", 0)
    if page.error <> invalid then return page
    if page.items.Count() = 0 then return { error: "not found" }
    item = page.items[0]
    if item.kind <> "video" then
        folder = browseServer(server, objectId)
        if folder.error <> invalid then return folder
        return linkedFolder(item.title, folder, -1)
    end if
    folder = browseServer(server, page.parentId)
    index = -1
    if folder.error = invalid then index = indexOfId(folder.items, item.id)
    if index < 0 then return linkedFolder(server.title, { items: [item], subtitles: page.subtitles }, 0)
    title = server.title
    parent = browsePage(server, page.parentId, "BrowseMetadata", 0)
    if page.parentId <> "0" and parent.error = invalid and parent.items.Count() > 0 then title = parent.items[0].title
    return linkedFolder(title, folder, index)
end function

function linkedFolder(title as string, folder as object, index as integer) as object
    result = { title: title, items: folder.items, subtitles: folder.subtitles, focused: 0, play: index >= 0 }
    if index >= 0 then result.focused = index
    return result
end function

function indexOfId(items as object, id as string) as integer
    for i = 0 to items.Count() - 1
        if items[i].id = id then return i
    end for
    return -1
end function
