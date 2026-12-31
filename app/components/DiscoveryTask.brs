sub init()
    m.top.functionName = "discover"
end sub

sub discover()
    port = CreateObject("roMessagePort")
    m.top.observeField("rescan", port)
    fs = CreateObject("roFileSystem")
    servers = []
    locations = {} ' descriptions already read
    lastReport = ""
    clock = CreateObject("roTimespan")
    searches = 0
    nextSearch = 0
    udp = openSearchSocket(port)

    while true
        if clock.TotalMilliseconds() >= nextSearch then
            if udp = invalid then udp = openSearchSocket(port) ' network may come up late
            sendSearch(udp)
            searches = searches + 1
            ' Quick repeats because UDP packets get lost, then an occasional check.
            pause = 60000
            if searches < 5 then pause = 3000
            nextSearch = clock.TotalMilliseconds() + pause
        end if

        found = listUsbDrives(fs)
        found.Append(servers)
        report = FormatJson(found)
        if report <> lastReport then
            lastReport = report
            m.top.sources = found
        end if

        msg = wait(1500, port)
        if type(msg) = "roSocketEvent" and udp <> invalid then
            while udp.getCountRcvBuf() > 0
                location = headerValue(udp.receiveStr(4096), "location")
                if location <> "" and not locations.DoesExist(location) then
                    server = describeServer(location)
                    if server <> invalid then
                        locations[location] = true
                        addServer(servers, server)
                    end if
                end if
            end while
        else if type(msg) = "roSGNodeEvent" then
            ' Asked to look again: forget servers so ones that left disappear.
            servers = []
            locations = {}
            searches = 0
            nextSearch = 0
        end if
    end while
end sub

sub addServer(servers as object, server as object)
    ' A server on two network interfaces answers twice.
    for i = 0 to servers.Count() - 1
        if servers[i].id = server.id then
            servers[i] = server
            return
        end if
    end for
    servers.Push(server)
end sub

function openSearchSocket(port as object) as object
    addresses = CreateObject("roDeviceInfo").GetIPAddrs()
    for each name in addresses
        ' The socket must be bound to the TV's own address for multicast to leave it.
        own = CreateObject("roSocketAddress")
        own.setAddress(addresses[name] + ":0")
        target = CreateObject("roSocketAddress")
        target.setAddress("239.255.255.250:1900")
        udp = CreateObject("roDatagramSocket")
        udp.setMessagePort(port)
        if udp.setAddress(own) then
            udp.setMulticastTTL(4)
            udp.setSendToAddress(target)
            udp.notifyReadable(true)
            return udp
        end if
    end for
    return invalid
end function

sub sendSearch(udp as object)
    if udp = invalid then return
    crlf = Chr(13) + Chr(10)
    q = Chr(34)
    for each target in ["urn:schemas-upnp-org:device:MediaServer:1", "urn:schemas-upnp-org:service:ContentDirectory:1"]
        udp.sendStr("M-SEARCH * HTTP/1.1" + crlf + "HOST: 239.255.255.250:1900" + crlf + "MAN: " + q + "ssdp:discover" + q + crlf + "MX: 2" + crlf + "ST: " + target + crlf + crlf)
    end for
end sub

function headerValue(text as string, name as string) as string
    for each line in text.Split(Chr(10))
        colon = Instr(1, line, ":")
        if colon > 1 then
            if LCase(Left(line, colon - 1).Trim()) = name then return Mid(line, colon + 1).Trim()
        end if
    end for
    return ""
end function
