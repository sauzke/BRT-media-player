' DLNA/UPnP: device descriptions, folder browsing and choosing a stream.

function httpRequest(url as string, body = "" as string, headers = {} as object, timeoutMs = 8000 as integer) as object
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetMessagePort(port)
    transfer.SetUrl(url)
    transfer.RetainBodyOnError(true)
    for each name in headers
        transfer.AddHeader(name, headers[name])
    end for
    if body <> "" then started = transfer.AsyncPostFromString(body) else started = transfer.AsyncGetToString()
    if started then
        msg = wait(timeoutMs, port)
        if type(msg) = "roUrlEvent" then return { code: msg.GetResponseCode(), text: msg.GetString() }
        transfer.AsyncCancel()
    end if
    return { code: -1, text: "" }
end function

function localName(element as object) as string
    parts = element.GetName().Split(":")
    return parts.Peek()
end function

function xmlChildren(element as object) as object
    children = element.GetChildElements()
    if children = invalid then return []
    return children
end function

function xmlChild(element as object, name as string) as object
    for each child in xmlChildren(element)
        if localName(child) = name then return child
    end for
    return invalid
end function

function xmlText(element as object, name as string) as string
    child = xmlChild(element, name)
    if child = invalid then return ""
    return child.GetText().Trim()
end function

' Attribute by name, with or without a namespace prefix.
function xmlAttribute(element as object, name as string) as string
    attributes = element.GetAttributes()
    for each key in attributes
        if LCase(key.Split(":").Peek()) = LCase(name) then return attributes[key]
    end for
    return ""
end function

function xmlEscape(text as string) as string
    return text.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace(Chr(34), "&quot;")
end function

function resolveUrl(base as string, link as string) as string
    if Instr(1, link, "://") > 0 then return link
    parts = base.Split("/")
    host = parts[0] + "//" + parts[2]
    if Left(link, 1) = "/" then return host + link
    if parts.Count() <= 3 then return host + "/" + link
    parts.Pop()
    return parts.Join("/") + "/" + link
end function

' Read a device description; invalid unless it offers a ContentDirectory.
function describeServer(location as string) as object
    response = httpRequest(location, "", {}, 5000)
    if response.code <> 200 then return invalid
    return parseDescription(response.text, location)
end function

function parseDescription(text as string, location as string) as object
    root = CreateObject("roXMLElement")
    if not root.Parse(text) then return invalid
    device = xmlChild(root, "device")
    if device = invalid then return invalid
    service = findContentDirectory(device)
    if service = invalid then return invalid
    base = xmlText(root, "URLBase")
    if base = "" then base = location
    title = xmlText(device, "friendlyName")
    if title = "" then title = "Media server"
    id = xmlText(device, "UDN")
    if id = "" then id = location
    return {
        kind: "server", id: id, title: title, badge: "DLNA", detail: "Media server (" + location.Split("/")[2].Split(":")[0] + ")"
        objectId: "0", controlUrl: resolveUrl(base, xmlText(service, "controlURL")), serviceType: xmlText(service, "serviceType")
    }
end function

function findContentDirectory(device as object) as object
    services = xmlChild(device, "serviceList")
    if services <> invalid then
        for each service in xmlChildren(services)
            if Instr(1, xmlText(service, "serviceType"), ":ContentDirectory:") > 0 then return service
        end for
    end if
    devices = xmlChild(device, "deviceList")
    if devices <> invalid then
        for each child in xmlChildren(devices)
            found = findContentDirectory(child)
            if found <> invalid then return found
        end for
    end if
    return invalid
end function

' The fields to ask for. MiniDLNA leaves subtitle links out of a request for
' everything ("*") and only sends them when they are named.
function browseFilter() as string
    fields = "dc:title,upnp:class,res,res@protocolInfo,res@size,res@duration"
    fields = fields + ",sec:CaptionInfo,sec:CaptionInfoEx,pv:subtitleFileType,pv:subtitleFileUri"
    return fields + ",res@pv:subtitleFileType,res@pv:subtitleFileUri"
end function

function browseServer(server as object, objectId as string) as object
    result = { items: [], subtitles: [] }
    start = 0
    while start < 10000
        page = browsePage(server, objectId, "BrowseDirectChildren", start)
        if page.error <> invalid then return page
        result.items.Append(page.items)
        result.subtitles.Append(page.subtitles)
        start = start + page.returned
        if page.returned = 0 or start >= page.total then exit while
    end while
    sortItems(result.items)
    result.subtitles = uniqueSubtitles(result.subtitles)
    return result
end function

' With the flag "BrowseMetadata" the entry itself, otherwise up to 200 of its children.
function browsePage(server as object, objectId as string, flag as string, start as integer) as object
    q = Chr(34)
    body = "<?xml version=" + q + "1.0" + q + " encoding=" + q + "utf-8" + q + "?>"
    body = body + "<s:Envelope xmlns:s=" + q + "http://schemas.xmlsoap.org/soap/envelope/" + q + " s:encodingStyle=" + q + "http://schemas.xmlsoap.org/soap/encoding/" + q + "><s:Body>"
    body = body + "<u:Browse xmlns:u=" + q + server.serviceType + q + "><ObjectID>" + xmlEscape(objectId) + "</ObjectID><BrowseFlag>" + flag + "</BrowseFlag><Filter>" + browseFilter() + "</Filter>"
    body = body + "<StartingIndex>" + start.ToStr() + "</StartingIndex><RequestedCount>200</RequestedCount><SortCriteria></SortCriteria></u:Browse></s:Body></s:Envelope>"
    headers = { "Content-Type": "text/xml; charset=" + q + "utf-8" + q }
    headers["SOAPACTION"] = q + server.serviceType + "#Browse" + q
    response = httpRequest(server.controlUrl, body, headers, 20000)
    if response.code <> 200 then return { error: "The media server did not respond (code " + response.code.ToStr() + "). Check that it is still running." }
    page = parseBrowseResponse(response.text, server.controlUrl)
    if page = invalid then return { error: "The media server sent a reply this app could not read." }
    return page
end function

function uniqueSubtitles(list as object) as object
    seen = {}
    seen.SetModeCaseSensitive()
    out = []
    for each s in list
        if not seen.DoesExist(s.url) then
            seen[s.url] = true
            out.Push(s)
        end if
    end for
    out.SortBy("name", "i")
    return out
end function

function parseBrowseResponse(text as string, baseUrl as string) as object
    envelope = CreateObject("roXMLElement")
    if not envelope.Parse(text) then return invalid
    body = xmlChild(envelope, "Body")
    if body = invalid then return invalid
    response = xmlChild(body, "BrowseResponse")
    if response = invalid then return invalid
    didl = CreateObject("roXMLElement")
    if not didl.Parse(xmlText(response, "Result")) then return invalid

    page = { items: [], subtitles: [], total: Val(xmlText(response, "TotalMatches"), 10), returned: 0, parentId: "0" }
    for each entry in xmlChildren(didl)
        page.returned = page.returned + 1
        if page.returned = 1 then page.parentId = xmlAttribute(entry, "parentID")
        title = xmlText(entry, "title")
        id = xmlAttribute(entry, "id")
        if localName(entry) = "container" then
            page.items.Push({ kind: "folder", id: id, title: title, badge: "DIR", detail: "", objectId: id })
        else if localName(entry) = "item" then
            addDidlItem(page, entry, id, title, baseUrl)
        end if
    end for
    ' Servers that do not know the total report 0.
    if page.total = 0 then page.total = 2147483647
    return page
end function

sub addDidlItem(page as object, entry as object, id as string, title as string, baseUrl as string)
    streams = []
    subtitles = []
    duration = ""
    size = ""
    for each child in xmlChildren(entry)
        name = localName(child)
        link = child.GetText().Trim()
        if name = "res" then
            for each attribute in ["subtitleFileUri", "subtitleFileUrl"]
                extra = xmlAttribute(child, attribute)
                if extra <> "" then subtitles.Push(resolveUrl(baseUrl, extra))
            end for
            protocol = xmlAttribute(child, "protocolInfo")
            fields = protocol.Split(":")
            mime = ""
            if fields.Count() > 2 then mime = LCase(fields[2])
            if link = "" then
                ' nothing to open
            else if Instr(1, mime, "srt") > 0 or Instr(1, mime, "subrip") > 0 or isSubtitleExtension(Right(mime, 3)) or isSubtitleExtension(urlExtension(link)) then
                subtitles.Push(resolveUrl(baseUrl, link))
            else if Left(mime, 6) = "video/" or Instr(1, mime, "mpegurl") > 0 or (mime = "application/octet-stream" and isVideoName(title)) then
                streams.Push(streamFor(resolveUrl(baseUrl, link), mime, protocol, title, streams.Count()))
                if duration = "" then duration = xmlAttribute(child, "duration").Split(".")[0]
                if size = "" and xmlAttribute(child, "size") <> "" then size = sizeText(Val(xmlAttribute(child, "size")))
            end if
        else if (name = "CaptionInfoEx" or name = "CaptionInfo") and link <> "" then
            kind = LCase(xmlAttribute(child, "type"))
            if kind = "" or isSubtitleExtension(kind) then subtitles.Push(resolveUrl(baseUrl, link))
        end if
    end for

    own = []
    label = title
    if isVideoName(title) then label = baseName(title)
    for each url in uniqueStrings(subtitles)
        name = label
        ext = fileExtension(label)
        if isSubtitleExtension(ext) then
            name = baseName(label)
        else
            ext = urlExtension(url)
            if not isSubtitleExtension(ext) then ext = "srt"
        end if
        if own.Count() > 0 then name = name + " (" + (own.Count() + 1).ToStr() + ")"
        name = name + "." + ext
        own.Push({ name: name, url: url })
    end for
    page.subtitles.Append(own)
    if streams.Count() = 0 then return

    streams.SortBy("rank")
    candidates = []
    for each s in streams
        candidates.Push({ url: s.url, format: s.format })
    end for
    ' Last resort: let the player identify the best stream by itself.
    if candidates[0].format <> "" then candidates.Push({ url: candidates[0].url, format: "" })
    detail = duration
    if size <> "" and detail <> "" then detail = detail + "   "
    page.items.Push({ kind: "video", id: id, title: title, badge: streams[0].badge, detail: detail + size, candidates: candidates, subtitles: own })
end sub

function uniqueStrings(list as object) as object
    seen = {}
    seen.SetModeCaseSensitive()
    out = []
    for each s in list
        if not seen.DoesExist(s) then out.Push(s)
        seen[s] = true
    end for
    return out
end function

function urlExtension(url as string) as string
    ext = fileExtension(url.Split("?")[0].Split("/").Peek())
    if Len(ext) > 5 then return ""
    return ext
end function

' Rank a stream: the original file first, then the server's converted copies, and
' containers Roku cannot open at all (AVI, WMV, FLV) last.
function streamFor(url as string, mime as string, protocol as string, title as string, index as integer) as object
    formats = {
        "video/mp4": "mp4", "video/x-m4v": "mp4", "video/quicktime": "mp4"
        "video/x-matroska": "mkv", "video/x-mkv": "mkv", "video/matroska": "mkv", "video/webm": "mkv"
        "video/mp2t": "ts", "video/vnd.dlna.mpeg-tts": "ts"
    }
    format = ""
    if formats.DoesExist(mime) then format = formats[mime]
    if Instr(1, mime, "mpegurl") > 0 then format = "hls"
    if format = "" then format = streamFormatFor(urlExtension(url))

    rank = index
    if Instr(1, protocol, "DLNA.ORG_CI=1") > 0 then rank = rank + 100
    for each bad in ["avi", "divx", "msvideo", "wmv", "asf", "flv"]
        if Instr(1, mime, bad) > 0 then
            rank = rank + 1000
            exit for
        end if
    end for
    badge = UCase(format)
    if isVideoName(title) then
        badge = UCase(fileExtension(title))
    else if badge = "" then
        badge = "VIDEO"
    end if
    return { url: url, format: format, rank: rank, badge: badge }
end function
