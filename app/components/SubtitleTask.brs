sub init()
    m.top.functionName = "loadSubtitles"
end sub

sub loadSubtitles()
    request = m.top.request
    path = request.url
    if LCase(Left(path, 4)) = "http" then
        path = "tmp:/subtitle"
        if not download(request.url, path) then
            m.top.result = { error: "The subtitle file could not be downloaded." }
            return
        end if
    end if
    bytes = CreateObject("roByteArray")
    if not bytes.ReadFile(path) or bytes.Count() = 0 then
        m.top.result = { error: "The subtitle file could not be read." }
        return
    end if
    if bytes.Count() > 4000000 then
        m.top.result = { error: "This does not look like a subtitle file." }
        return
    end if
    decoded = decodeSubtitleBytes(bytes)
    cues = parseSubtitles(decoded.text)
    if cues.starts.Count() = 0 then
        m.top.result = { error: "No subtitles were found in this file." }
    else
        m.top.result = { cues: cues }
    end if
end sub

function download(url as string, path as string) as boolean
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetMessagePort(port)
    transfer.SetUrl(url)
    if not transfer.AsyncGetToFile(path) then return false
    msg = wait(15000, port)
    if type(msg) = "roUrlEvent" then return msg.GetResponseCode() = 200
    transfer.AsyncCancel()
    return false
end function
