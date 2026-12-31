' Language codes as found in video files: { short, name }. Files use three letters
' (sometimes two variants of them) or two, with an optional region ("pt-BR").
function languageOf(code as string) as object
    if m.languages = invalid then
        m.languages = {}
        list = "en eng English|ja jpn Japanese|zh chi,zho Chinese|ko kor Korean|es spa Spanish|fr fre,fra French|de ger,deu German"
        list = list + "|it ita Italian|pt por Portuguese|ru rus Russian|uk ukr Ukrainian|pl pol Polish|cs cze,ces Czech|sk slo,slk Slovak"
        list = list + "|hu hun Hungarian|ro rum,ron Romanian|bg bul Bulgarian|hr hrv Croatian|sr srp Serbian|sl slv Slovenian|el gre,ell Greek"
        list = list + "|tr tur Turkish|ar ara Arabic|he heb Hebrew|fa per,fas Persian|hi hin Hindi|bn ben Bengali|ta tam Tamil|te tel Telugu"
        list = list + "|th tha Thai|vi vie Vietnamese|id ind Indonesian|ms may,msa Malay|fil fil Filipino|nl dut,nld Dutch|sv swe Swedish"
        list = list + "|no nor,nob Norwegian|da dan Danish|fi fin Finnish|et est Estonian|lv lav Latvian|lt lit Lithuanian|ca cat Catalan"
        for each entry in list.Split("|")
            parts = entry.Split(" ")
            language = { short: parts[0], name: parts[2] }
            m.languages[parts[0]] = language
            for each long in parts[1].Split(",")
                m.languages[long] = language
            end for
        end for
    end if
    found = m.languages[LCase(code).Split("-")[0]]
    if found <> invalid then return found
    ' Unknown codes are shown as they are.
    return { short: LCase(Left(code, 2)), name: code }
end function

' What to call a track in the menu, such as "English - SDH (SRT)".
function trackLabel(track as object, id as dynamic, number as integer) as string
    parts = []
    if track.Language <> invalid and track.Language <> "" and track.Language <> "und" then parts.Push(languageOf(track.Language).name)
    for each text in [track.Description, track.Name]
        if text <> invalid and text <> "" and parts.Count() < 2 then parts.Push(text)
    end for
    if parts.Count() = 0 then
        parts.Push("Track " + number.ToStr())
        if id <> invalid and track.mkvNumber = invalid then parts.Push(id)
    end if
    label = parts.Join(" - ")
    if track.mkvNumber = invalid then return label
    if track.forced and Instr(1, LCase(label), "forced") = 0 then label = label + " - Forced"
    if track.forDeaf and Instr(1, LCase(label), "sdh") = 0 then label = label + " - SDH"
    return label + " (" + track.format + ")"
end function
