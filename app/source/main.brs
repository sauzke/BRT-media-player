sub main(args as dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.setMessagePort(port)
    scene = screen.CreateScene("MainScene")
    screen.show()
    scene.observeField("exitApp", port)
    memory = watchMemory(port)
    input = CreateObject("roInput")
    input.SetMessagePort(port)
    ' Tells Roku how long the start took. With a deep link it is over once the
    ' video plays, which the scene reports.
    if not openDeepLink(scene, args, true) then scene.signalBeacon("AppLaunchComplete")
    while true
        msg = wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.isScreenClosed() then return
        if type(msg) = "roSGNodeEvent" and msg.getField() = "exitApp" then return
        if type(msg) = "roInputEvent" and msg.isInput() then openDeepLink(scene, msg.getInfo(), false)
        if memoryIsLow(msg, memory) then scene.freeMemory = true
    end while
end sub

' Roku names a video to open when it starts the app, or while the app is running.
function openDeepLink(scene as object, info as dynamic, atLaunch as boolean) as boolean
    if info = invalid or info.contentId = invalid or info.contentId = "" then return false
    scene.link = { contentId: info.contentId, atLaunch: atLaunch }
    return true
end function

' Ask for warnings when the app or the whole TV runs short of memory. Some old models
' cannot watch the app itself.
function watchMemory(port as object) as object
    memory = { device: CreateObject("roDeviceInfo"), monitor: CreateObject("roAppMemoryMonitor") }
    memory.device.SetMessagePort(port)
    memory.device.EnableLowGeneralMemoryEvent(true)
    if memory.monitor <> invalid then
        memory.monitor.SetMessagePort(port)
        memory.monitor.EnableMemoryWarningEvent(true)
        print "Memory limits: "; FormatJson(memory.monitor.GetChannelMemoryLimit())
    end if
    return memory
end function

function memoryIsLow(msg as object, memory as object) as boolean
    if type(msg) = "roAppMemoryNotificationEvent" then
        percent = memory.monitor.GetMemoryLimitPercent()
        print "Memory used: "; percent; "%, free: "; memory.monitor.GetChannelAvailableMemory(); " KB"
        return percent >= 85
    else if type(msg) = "roDeviceInfoEvent" then
        info = msg.GetInfo()
        return info <> invalid and info.generalMemoryLevel <> invalid and info.generalMemoryLevel <> "normal"
    end if
    return false
end function
