sub init()
    m.focus = m.top.findNode("focus")
    m.badge = m.top.findNode("badge")
    m.badgeBox = m.top.findNode("badgeBox")
    m.title = m.top.findNode("title")
    m.detail = m.top.findNode("detail")
    m.title.font = m.global.fonts.row
    m.detail.font = m.global.fonts.small
    m.badge.font = m.global.fonts.badge
end sub

sub showContent()
    item = m.top.itemContent
    if item = invalid then return
    m.title.text = item.title
    m.badge.text = item.shortDescriptionLine1
    m.detail.text = item.shortDescriptionLine2
    if item.shortDescriptionLine1 = "DIR" then m.badgeBox.color = "0x8A6A1FFF" else m.badgeBox.color = "0x2A3344FF"
end sub

sub showFocus()
    if m.top.listHasFocus then m.focus.opacity = m.top.focusPercent else m.focus.opacity = 0
end sub
