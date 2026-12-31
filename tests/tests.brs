' Logic tests; run with: npm test
sub main()
    m.passed = 0 : m.failed = 0
    cases = ParseJson(ReadAsciiFile("ext1:/fixtures/cases.json"))
    testEncodings(cases.encodings)
    for each c in cases.bidi
        got = displayText(c.input)
        check("bidi: " + c.input, got, c.expected)
    end for
    testText()
    testSrt()
    testAss()
    testMkv()
    testFiles()
    testDlna()
    testPositions()
    testLinks()
    print "RESULT passed="; m.passed; " failed="; m.failed
end sub

sub check(name as string, got as dynamic, want as dynamic)
    if FormatJson(got) = FormatJson(want) then
        m.passed = m.passed + 1
    else
        m.failed = m.failed + 1
        print "FAIL "; name; chr(10); "   got:  "; FormatJson(got); chr(10); "   want: "; FormatJson(want)
    end if
end sub

sub testEncodings(cases as object)
    for each c in cases
        bytes = CreateObject("roByteArray")
        bytes.ReadFile("ext1:/fixtures/" + c.file)
        decoded = decodeSubtitleBytes(bytes)
        check("detect " + c.file, decoded.encoding, c.enc)
        cues = parseSrt(decoded.text)
        check("text " + c.file, cues.texts, c.texts)
    end for
end sub

function eachCharTen(text as string) as float
    return utf8ToCodes(text).Count() * 10
end function

sub testText()
    check("decomposed Korean", displayText(codesToUtf8([&h1112, &h1161, &h11AB, &h1100, &h1173, &h11AF])), "한글")
    check("decomposed Japanese", displayText(codesToUtf8([&h30AB, &h3099, &h306F, &h309A])), "ガぱ")
    check("Hindi vowel order", displayText("अधिकार स्थिति"), codesToUtf8([&h905, &h93F, &h927, &h915, &h93E, &h930, &h20, &h93F, &h938, &h94D, &h925, &h93F, &h924]))
    check("Tamil split vowel", displayText("கொ"), codesToUtf8([&hBC6, &hB95, &hBBE]))
    check("correction off", displayText("अधि שלום", false), "अधि שלום")
    check("wrap words", layoutLines("one two three four", 100, true, eachCharTen), ["one two", "three four"])
    check("wrap Chinese", layoutLines("人人生而自由，在尊严", 60, true, eachCharTen), ["人人生而自", "由，在尊严"])
    check("wrap long word", layoutLines("abcdefghijklmno", 60, true, eachCharTen), ["abcdef", "ghijkl", "mno"])
    check("wrap Hebrew keeps reading order", layoutLines("אבג דהו זחט", 80, true, eachCharTen), ["והד גבא", "טחז"])
    check("wrap Korean at spaces", layoutLines("모든 인간은 태어날", 70, true, eachCharTen), ["모든 인간은", "태어날"])
end sub

sub testSrt()
    lf = chr(10)
    cues = parseSrt("1" + lf + "00:00:05,000 --> 00:00:06,000" + lf + "second" + lf + "2" + lf + "0:00:01.5 --> 00:00:04,250 X1:10" + lf + "1984" + lf + lf + "3" + lf + "01:00:00,000 --> 01:00:01,000" + lf + "42" + lf)
    check("sorted, tolerant", cues.texts, ["1984", "second", "42"])
    check("times", cues.starts, [1.5, 5, 3600])
    check("before", shownAt(cues, 1.0), "")
    check("during", shownAt(cues, 4.0), "1984")
    check("gap", shownAt(cues, 4.5), "")
    check("numeric last line", shownAt(cues, 3600.5), "42")
    check("entities and tags", cleanSubtitle("<font color='red'>A &amp; B</font> <3 {\an8}{x}"), "A & B <3 {x}")
    check("garbage", parseSrt("not a subtitle").texts, [])
end sub

' "text" for the bottom, "place: text" elsewhere, joined with " / ".
function shownAt(cues as object, seconds as float) as string
    parts = []
    for each block in visibleCues(cues, seconds)
        if block.place = "bottom" then parts.Push(block.text) else parts.Push(block.place + ": " + block.text)
    end for
    return parts.Join(" / ")
end function

sub testAss()
    lf = chr(13) + chr(10)
    head = chr(&hFEFF) + "[Script Info]" + lf + "Title: x" + lf + lf + "[V4+ Styles]" + lf + "Format: Name, Fontname" + lf + "Style: Default,Arial" + lf + lf + "[Events]" + lf
    format = "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text" + lf
    body = "Dialogue: 0,0:00:05.00,0:00:06.50,Default,,0,0,0,,Second, with commas, kept" + lf
    body = body + "Comment: 0,0:00:01.00,0:00:09.00,Default,,0,0,0,,not shown" + lf
    body = body + "Dialogue: 0,0:00:01.25,0:00:04.00,Default,Name,0,0,0,,{\an8\i1}First{\i0} line\N second\hline{note}" + lf
    body = body + "Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,{\pos(1,2)\p1}m 0 0 l 10 10{\p0}" + lf
    body = body + "Dialogue: 0,1:00:00.00,1:00:01.00,Default,,0,0,0,,人人{\k20}生而 {open" + lf
    cues = parseSubtitles(head + format + body + "[Fonts]" + lf + "Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,no")
    check("ass texts", cues.texts, ["First line" + chr(10) + "second line", "Second, with commas, kept", "人人生而 {open"])
    check("ass times", [cues.starts, cues.ends], [[1.25, 5, 3600], [4, 6.5, 3601]])
    check("ass without format line", parseSubtitles(head + body).texts, cues.texts)
    ssa = "[Events]" + lf + "Format: Marked, Start, End, Text" + lf + "Dialogue: Marked=0,0:00:01.00,0:00:02.00,Old, style" + lf
    check("ssa column order", parseSubtitles(ssa).texts, ["Old, style"])
    check("ass text in an .srt file", parseSubtitles("[Script Info]" + lf + ssa).texts, ["Old, style"])
    check("srt still recognised", parseSubtitles("1" + lf + "00:00:01,000 --> 00:00:02,000" + lf + "Hi" + lf).texts, ["Hi"])
    check("ass garbage", parseSubtitles("[Events]" + lf + "Dialogue: 1,2" + lf + "Dialogue: 0,x,y,,,,,,,z").texts, [])

    ' One long line with many short ones on top of it.
    many = "[Events]" + lf + "Dialogue: 0,0:00:01.00,0:01:00.00,,,0,0,0,,Long" + lf
    for i = 10 to 40
        many = many + "Dialogue: 0,0:00:" + i.ToStr() + ".00,0:00:" + i.ToStr() + ".50,,,0,0,0,,x" + i.ToStr() + lf
    end for
    cues = parseSubtitles(many)
    check("long line stays", shownAt(cues, 40.2), "Long" + chr(10) + "x40")
    check("long line alone", shownAt(cues, 40.7), "Long")
    check("after all", shownAt(cues, 61), "")

    signs = "[Script Info]" + lf + "PlayResX: 100" + lf + "PlayResY: 100" + lf + "[Events]" + lf + "Dialogue: 0,0:00:01.00,0:00:09.00,,,0,0,0,,Speech" + lf
    for each word in ["Shop", "Shop", "Open"]
        signs = signs + "Dialogue: 0,0:00:02.00,0:00:09.00,,,0,0,0,,{\pos(10,20)}" + word + lf
    end for
    check("signs in place, repeats once", shownAt(parseSubtitles(signs), 3), "Speech / 2,0.1,0.2: Shop / 2,0.1,0.2: Open")
    for each letter in ["a", "b", "c", "d", "人人"]
        signs = signs + "Dialogue: 0,0:00:02.00,0:00:09.00,,,0,0,0,,{\move(1,2,3,4)}" + letter + lf
    end for
    check("animation hidden, signs kept", shownAt(parseSubtitles(signs), 3), "Speech / 2,0.1,0.2: Shop / 2,0.1,0.2: Open")

    ' Lyrics in two places while someone talks.
    song = "[V4+ Styles]" + lf + "Format: Name, Alignment" + lf + "Style: Talk,2" + lf + "Style: Song,8" + lf + "Style: Mid,5" + lf + "[Events]" + lf
    song = song + "Dialogue: 0,0:00:01.00,0:00:09.00,Talk,,0,0,0,,Words" + lf + "Dialogue: 0,0:00:01.00,0:00:09.00,Song,,0,0,0,,La la" + lf
    song = song + "Dialogue: 0,0:00:02.00,0:00:09.00,Talk,,0,0,0,,{\i1\an8}Romaji" + lf + "Dialogue: 0,0:00:08.00,0:00:09.00,Mid,,0,0,0,,Center" + lf
    check("song at the top", shownAt(parseSubtitles(song), 1.5), "Words / top: La la")
    check("override beats style", shownAt(parseSubtitles(song), 3), "Words / top: La la" + chr(10) + "Romaji")
    check("middle", shownAt(parseSubtitles(song), 8.5), "Words / top: La la" + chr(10) + "Romaji / middle: Center")
    old = "[V4 Styles]" + lf + "Format: Name, Alignment" + lf + "Style: S,6" + lf + "[Events]" + lf + "Dialogue: Marked=0,0:00:01.00,0:00:09.00,S,,0,0,0,,Old top" + lf + "Dialogue: Marked=0,0:00:01.00,0:00:09.00,S,,0,0,0,,{\a2}Old bottom" + lf
    check("ssa alignment", shownAt(parseSubtitles(old), 3), "Old bottom / top: Old top")
    ' Each letter twice (outline and fill), out of order.
    letters = "[Script Info]" + lf + "PlayResX: 100" + lf + "PlayResY: 100" + lf + "[Events]" + lf
    for each glyph in [[40, "l"], [10, "I"], [30, "a"], [20, ""], [43, "l"], [50, " "], [60, "人"], [70, "."]]
        for each layer in ["\blur6", "\1c&HFFFFFF&"]
            letters = letters + "Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,{\an5\pos(" + glyph[0].ToStr() + ",6)" + layer + "}" + glyph[1] + lf
        end for
    end for
    check("letters joined", shownAt(parseSubtitles(letters), 2), "5,0.4,0.06: I all 人.")
    signs = "[Events]" + lf + "Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,{\pos(38.4,28.8)}A" + lf + "Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,{\pos(192,28.8)}B" + lf
    check("two short signs stay apart", parseSubtitles(signs).texts, ["A", "B"])
    check("srt at the top", shownAt(parseSubtitles("1" + lf + "00:00:01,000 --> 00:00:02,000" + lf + "{\an8}Up" + lf), 1.5), "top: Up")
end sub

sub testMkv()
    mkv = openMkv("ext1:/mkv/tracks.mkv")
    check("mkv tracks", [mkv.tracks.Count(), mkv.otherTextTracks], [3, 0])
    track = mkv.tracks[1]
    check("mkv track", [track.name, track.language, track.codec], ["Second name", "jpn", "S_TEXT/ASS"])
    script = newAssScript()
    for each line in subtitleLines(track.header)
        readAssLine(script, line.Trim())
    end for
    index = readMkvIndex(mkv, track.number)
    cues = []
    seen = {}
    for each line in index
        found = readMkvLine(mkv, track, script, line)
        check("mkv line readable", found <> invalid, true)
        for each cue in found
            if not seen.DoesExist(cue.rank.ToStr()) then cues.Push(cue)
            seen[cue.rank.ToStr()] = true
        end for
    end for
    sortCues(cues)
    cues = packCues(cues)
    check("mkv times", [cues.starts, cues.ends], [[1, 1, 20, 20, 22, 600], [4, 4, 24, 24, 24, 602]])
    check("mkv placement", shownAt(cues, 2), "Second one, with comma / top: Ля ля 人人")
    check("mkv override", shownAt(cues, 23), "English / top: Romaji / 2,0.5,0.25: Sign")
    check("mkv late", shownAt(cues, 601), "Late")
    srt = mkv.tracks[2]
    check("mkv srt track", [srt.format, srt.forced, srt.isDefault, srt.name], ["SRT", true, false, "Songs"])
    list = []
    for each line in readMkvIndex(mkv, srt.number)
        list.Append(readMkvLine(mkv, srt, script, line))
    end for
    sortCues(list)
    check("mkv srt placement", shownAt(packCues(list), 2), "Down / top: Up" + chr(10) + "there")
    check("mkv companion", [forcedCompanion(mkv, mkv.tracks[0]).number, forcedCompanion(mkv, track), forcedCompanion(mkv, srt)], [srt.number, invalid, invalid])
    both = readMkvIndex(mkv, track.number, srt.number)
    counts = {}
    for each line in both
        key = line.number.ToStr()
        if counts[key] = invalid then counts[key] = 0
        counts[key] = counts[key] + 1
    end for
    check("mkv two tracks at once", [counts[track.number.ToStr()], counts[srt.number.ToStr()]], [index.Count(), readMkvIndex(mkv, srt.number).Count()])
    full = [{ start: 10.0, finish: 14.0, text: "a" }]
    fillGaps(full, [{ start: 12.0, finish: 13.0, text: "covered" }, { start: 13.9, finish: 18.0, text: "song" }, { start: 14.0, finish: 18.0, text: "song 2" }])
    texts = []
    for each cue in full
        texts.Push(cue.text)
    end for
    check("fill gaps", texts, ["a", "song", "song 2"])
    check("track label", trackLabel({ mkvNumber: 3, Language: "eng", Description: "", format: "SRT", forced: true, forDeaf: false }, "x", 1), "English - Forced (SRT)")
    check("track label with name", trackLabel({ mkvNumber: 3, Language: "fre", Description: "SDH", format: "ASS", forced: false, forDeaf: true }, "x", 1), "French - SDH (ASS)")
    check("track label from Roku", trackLabel({ TrackName: "a/1" }, "a/1", 2), "Track 2 - a/1")
    check("languages", [languageOf("spa").short, languageOf("pt-BR").name, languageOf("xyz").name], ["es", "Portuguese", "xyz"])
    check("not an mkv", openMkv("ext1:/dlna/browse.xml"), invalid)
    check("missing file", openMkv("ext1:/none.mkv"), invalid)
    bytes = CreateObject("roByteArray")
    bytes.FromHexString("42868104AC01FFFFFFFFFFFFFF")
    check("ebml two-byte id", ebmlAt(bytes, 0), { id: &h4286, body: 3, size: 1 })
    bytes.FromHexString("1F43B6750C0000002B00000000")
    check("ebml size over 4 GB", ebmlAt(bytes, 0).size.ToStr(), "17179869227")
end sub

sub testFiles()
    items = []
    for each name in ["Show 10.mkv", "show 2.mkv", "Étoile.mp4", "Show 1.mkv"]
        items.Push({ kind: "video", title: name })
    end for
    items.Push({ kind: "folder", title: "Z folder" })
    sortItems(items)
    names = []
    for each item in items
        names.Push(item.title)
    end for
    check("natural sort", names, ["Z folder", "Show 1.mkv", "show 2.mkv", "Show 10.mkv", "Étoile.mp4"])
    check("next video", [nextVideo(items, 1), nextVideo(items, 4), nextVideo([items[1]], 0), nextVideo([items[1], items[0], items[2]], 0)], [2, -1, -1, 2])
    subs = [{ name: "电影.en.srt", url: "1" }, { name: "电影.SRT", url: "2" }, { name: "Other.srt", url: "3" }, { name: "Movie 2.srt", url: "4" }]
    check("same name", matchSubtitle({ title: "电影.mkv", subtitles: [] }, subs).url, "2")
    check("language tag", matchSubtitle({ title: "电影.mkv", subtitles: [] }, [subs[0]]).url, "1")
    check("no false match", matchSubtitle({ title: "Movie.mkv", subtitles: [] }, subs), invalid)
    check("server-linked", matchSubtitle({ title: "电影", subtitles: [{ name: "x", url: "9" }] }, subs).url, "9")
    both = [{ name: "Film.ass", url: "5" }, { name: "Film.en.ass", url: "6" }, { name: "Film.en.srt", url: "7" }, { name: "Film.srt", url: "8" }]
    film = { title: "Film.mkv", subtitles: [] }
    check("srt before ass", matchSubtitle(film, both).url, "8")
    check("ass alone", matchSubtitle(film, [both[0], both[2]]).url, "5")
    check("tagged srt before ass", matchSubtitle(film, [both[1], both[2]]).url, "7")
    fs = CreateObject("roFileSystem")
    listing = listUsbFolder(fs, "ext1:/usb/")
    names = []
    for each item in listing.items
        names.Push(item.title)
    end for
    check("usb names", names, ["Séries", "Movie 2.mp4", "Movie 10.mp4", "فيلم جديد.mp4", "电影 第一集.mp4"])
    check("usb subtitles", listing.subtitles.Count(), 4)
    check("size", sizeText(1610612736.0), "1.5 GB")
end sub

sub testDlna()
    base = "http://192.168.1.5:8200/ctl/ContentDir"
    check("asks for subtitles by name", [Instr(1, browseFilter(), "*"), Instr(1, browseFilter(), "sec:CaptionInfoEx") > 0, Instr(1, browseFilter(), "res@pv:subtitleFileUri") > 0], [0, true, true])
    check("relative url", resolveUrl("http://a:1/x/desc.xml", "ctl"), "http://a:1/x/ctl")
    check("root url", resolveUrl("http://a:1", "/ctl"), "http://a:1/ctl")
    server = parseDescription(ReadAsciiFile("ext1:/dlna/description.xml"), "http://192.168.1.5:8200/rootDesc.xml")
    check("server", [server.title, server.controlUrl, server.serviceType], ["家庭 Média", base, "urn:schemas-upnp-org:service:ContentDirectory:1"])
    page = parseBrowseResponse(ReadAsciiFile("ext1:/dlna/browse.xml"), base)
    check("counts", [page.items.Count(), page.subtitles.Count(), page.total, page.returned], [4, 5, 8, 8])
    check("folder", [page.items[0].kind, page.items[0].objectId, page.items[0].title], ["folder", "64$1&2", "Фильмы & сериалы"])
    mini = page.items[1]
    check("minidlna caption", [mini.title, mini.subtitles[0].url, mini.detail], ["千と千尋", "http://192.168.1.5:8200/Captions/7.srt", "2:04:35   1.5 GB"])
    check("minidlna streams", mini.candidates, [{ url: "http://192.168.1.5:8200/MediaItems/7.mkv", format: "mkv" }, { url: "http://192.168.1.5:8200/MediaItems/7.mkv", format: "" }])
    avi = page.items[2]
    check("avi prefers converted copy", avi.candidates[0].url, "http://192.168.1.5:8200/t/8.ts")
    check("avi original is last", avi.candidates[1].url, "http://192.168.1.5:8200/8.avi")
    check("res subtitle", page.items[3].subtitles[0].url, "http://192.168.1.5:8200/subs/9.srt")
    check("standalone srt item", page.subtitles[2].name, "Extra.srt")
    check("standalone ass item", page.subtitles[3], { name: "Extra.ass", url: "http://192.168.1.5:8200/files/12" })
    check("ass named by link", page.subtitles[4].name, "Notes.ass")
end sub

sub testPositions()
    usb = { id: "ext1:/Films/电影.mkv", title: "电影.mkv", detail: "1.5 GB", candidates: [{ url: "ext1:/Films/电影.mkv" }] }
    moved = { id: "ext2:/Films/电影.mkv", title: "电影.mkv", detail: "1.5 GB", candidates: [{ url: "ext2:/Films/电影.mkv" }] }
    other = { id: "ext1:/Else/电影.mkv", title: "电影.mkv", detail: "1.5 GB", candidates: [{ url: "ext1:/Else/电影.mkv" }] }
    dlna = { id: "64$1", title: "A", detail: "2:04:35", candidates: [{ url: "http://1.1.1.1/1.mkv" }] }
    dlna2 = { id: "64$2", title: "A", detail: "2:04:35", candidates: [{ url: "http://1.1.1.2/2.mkv" }] }
    check("key survives another address", [videoKey(usb) = videoKey(moved), videoKey(usb) = videoKey(other), videoKey(dlna) = videoKey(dlna2), Len(videoKey(dlna))], [true, false, true, 12])
    savePosition("a", 100)
    savePosition("b", 200)
    savePosition("a", 150)
    check("positions", [savedPosition("a"), savedPosition("b"), savedPosition("c")], [150, 200, 0])
    savePosition("a", 0)
    check("position forgotten", [savedPosition("a"), savedPosition("b")], [0, 200])
    for i = 1 to 200
        savePosition("k" + i.ToStr(), i)
    end for
    check("only the newest are kept", [savedPositions().Count(), savedPosition("b"), savedPosition("k1"), savedPosition("k200")], [200, 0, 1, 200])
    check("what to save", [positionToSave(20, 6000), positionToSave(3000.7, 6000), positionToSave(5950, 6000), positionToSave(500, 0)], [0, 3000, 0, 500])
end sub

sub testLinks()
    server = { id: "uuid:1-2", title: "NAS" }
    check("usb link", linkFor({ id: "ext1:/Films/A b.mkv" }, invalid), "usb:/Films/A b.mkv")
    check("dlna link", linkFor({ id: "64$1$2" }, server), "dlna:uuid:1-2|64$1$2")
    check("parse usb link", parseLink("usb:/Films/A b.mkv"), { path: "/Films/A b.mkv" })
    check("parse dlna link", parseLink("dlna:uuid:1-2|64$1|2"), { serverId: "uuid:1-2", objectId: "64$1|2" })
    for each bad in ["", "usb:", "usb:/", "dlna:", "dlna:|1", "dlna:x", "dlna:x|", "12345", invalid, 7]
        check("bad link", parseLink(bad), invalid)
    end for
    fs = CreateObject("roFileSystem")
    found = openUsbLink(fs, "/usb/" + listUsbFolder(fs, "ext1:/usb/").items.Peek().title)
    check("usb link opens", [found.title, found.play, found.focused, found.subtitles.Count() > 0], ["usb", true, found.items.Count() - 1, true])
    folder = openUsbLink(fs, "/usb/")
    check("usb folder link", [folder.title, folder.play, folder.items.Count()], ["usb", false, found.items.Count()])
    check("usb link not found", [openUsbLink(fs, "/usb/none.mkv").error, openUsbLink(fs, "/none/a.mkv").error], ["not found", "not found"])
end sub
