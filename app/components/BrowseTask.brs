sub init()
    m.top.functionName = "browse"
end sub

sub browse()
    request = m.top.request
    if request.link <> invalid then
        m.top.result = openLink(request.link, request.server)
    else if request.server <> invalid then
        m.top.result = browseServer(request.server, request.objectId)
    else
        m.top.result = listUsbFolder(CreateObject("roFileSystem"), request.path)
    end if
end sub
