I got really tired of the Roku TV Media for lack of language support so I build one with Claude.

# Better Roku Media Player

Plays videos from a USB drive or a DLNA server on the home network, with file
names and `.srt` or `.ass` subtitles in any language.

## Install on the TV

The TV needs Roku OS 15.1 or newer (Settings > System > About).

1. On the remote press Home x3, Up x2, Right, Left, Right, Left, Right. Enable the
   installer, choose a password, and note the address shown.
2. On a computer on the same network, open that address (`http://<TV address>`).
   User name `rokudev`, and your password.
3. Upload `dist/media-player.zip` and choose Install.

A TV holds one developer app at a time.

## Remote

| Button | While browsing | While playing |
| --- | --- | --- |
| OK / Play | open | pause, resume |
| Left / Right | | skip 10 s; hold to go faster |
| Rewind / Fast forward | | keep moving, faster over time; the same button, Play or OK stops and plays from there |
| Down | | Options: subtitles, audio, subtitle size, auto-play |
| Up | | show the progress bar |
| * | search for servers again (first screen) | same as Down, if the TV passes it on |
| Back | previous folder | cancel a rewind or fast forward, close the menu or bar, then stop |

With auto-play on, the next video in the folder starts when one ends, in the order of
the list. It is off at first, and the app remembers the choice.

A video that was stopped partway offers to resume there or start from the beginning. The
app remembers the last 200 such videos, but not ones stopped in the first 30 seconds or
the last minute. Auto-play always starts the next video from the beginning.

## Which subtitles are used

1. Subtitles inside the video, if there are any: the TV language first, then the track
   marked as default. Tracks marked "forced" have only signs and songs, so they
   come last. In an `.mkv` they fill the gaps of a full track in the same language.
2. Otherwise the file a DLNA server links to the video, or the one with the same
   name (`Film.srt`), or the same name plus a tag (`Film.en.srt`). `.ass` and `.ssa`
   work the same way; if there is also an `.srt`, that one is used.
3. Options (Down) > Subtitles lists every subtitle file in the folder.

Files that are not Unicode are recognised automatically.

## Deep links

A video can be opened from outside the app, for example by a phone shortcut:

    curl -d "" "http://<TV address>:8060/launch/dev?contentId=<id>&mediaType=movie"

While the app is running, use `/input` instead of `/launch/dev`. The id is one of these,
URL-encoded:

- `usb:/Films/Movie.mkv`: a path on a USB drive
- `dlna:<server id>|<item id>`: a video on a media server. Servers may give their videos
  new ids when they rebuild their library.

To find an id, play the video and read the `Deep link:` line in the developer console
(`telnet <TV address> 8085`). A folder's id opens the folder. Videos resume where they
were left.

## Limits

- Roku decodes the video, so the TV model decides what plays. MKV, MP4, MOV and
  WebM with H.264, H.265 or VP9 are the safe choices. AVI, WMV and FLV generally do not
  play from USB; a DLNA server that converts them will work.
- ASS subtitles keep their place on the screen, but not their fonts, colors or
  animation. Lyrics drawn letter by letter are put back together if the
  letters of a line appear and disappear together; otherwise they are hidden.
- ASS and SRT tracks inside an `.mkv` are read by the app itself, using its index. If
  that fails, and for all other tracks inside a video, Roku draws the subtitles
  with its own font and may ignore their place. Reading fails when the index does
  not list subtitles, when a DLNA server does not allow reading parts of a file,
  and possibly for files over 2 GB on USB, depending on the TV.
- Over DLNA, only subtitles the server publishes can be listed. MiniDLNA (used by
  TerraMaster and many other NAS boxes) publishes one `.srt` per video and never an
  `.ass`. Copy the `.ass` to the video's exact name with `.srt` at the end; the app
  recognises the format by its content.
- Hindi, Bengali, Tamil, Burmese, Khmer and similar scripts are readable, but
  joined consonants are drawn separately.

## Develop

    npm install
    npm run build     # checks the code and writes dist/media-player.zip
    npm test          # needs python3 with python-bidi and arabic-reshaper

`source/` holds the logic (text, encodings, SRT, ASS, MKV, DLNA, files), `components/` the
screens and background tasks. `tools/` rebuilds the font and the data tables.
Font licences are in `FONT-LICENSES.txt`.
