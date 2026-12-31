#!/usr/bin/env python3
"""Write tests/fixtures: subtitle files in many encodings plus expected results
computed by independent libraries (Python codecs, python-bidi, arabic-reshaper)."""
import json, sys, unicodedata
from pathlib import Path
import arabic_reshaper
from bidi.algorithm import get_display
sys.path.insert(0, str(Path(__file__).parent.parent / "tools"))

OUT = Path(__file__).parent / "fixtures"; OUT.mkdir(exist_ok=True)
# Deliberately different text from the detection samples in tools/build_data.py.
T = {
 "french": ("cp1252", ["Tous les êtres humains naissent libres et égaux", "en dignité et en droits. Garçon, l'été dernier…"]),
 "spanish": ("cp1252", ["¡Buenos días! ¿Cómo está usted?", "La niña comió más jamón que el león."]),
 "german": ("cp1252", ["Alle Menschen sind frei und gleich an Würde", "und Rechten geboren. Fußgänger überqueren die Straße."]),
 "portuguese": ("cp1252", ["Todos os seres humanos nascem livres e iguais", "A situação não está fácil. Até amanhã, irmão!"]),
 "swedish": ("cp1252", ["Alla människor är födda fria och lika", "i värde och rättigheter. Får jag gå på båten?"]),
 "polish": ("cp1250", ["Wszyscy ludzie rodzą się wolni i równi", "pod względem swej godności. Cześć, pączki są świeże."]),
 "czech": ("cp1250", ["Všichni lidé rodí se svobodní a sobě rovní", "co do důstojnosti. Děti běží přes řeku."]),
 "hungarian": ("cp1250", ["Minden emberi lény szabadon születik", "és egyenlő méltósága van. Jöjjön később, őrült nő!"]),
 "turkish": ("cp1254", ["Bütün insanlar hür, haysiyet ve haklar", "bakımından eşit doğarlar. Şimdi ağaç altındayım."]),
 "russian": ("cp1251", ["Все люди рождаются свободными и равными", "в своём достоинстве и правах. Быстрее, друзья!"]),
 "russian_koi8": ("koi8_r", ["Все люди рождаются свободными и равными", "в своём достоинстве и правах. Быстрее, друзья!"]),
 "ukrainian": ("cp1251", ["Всі люди народжуються вільними і рівними", "у своїй гідності та правах. Їжак з'їв яблуко."]),
 "greek": ("cp1253", ["Όλοι οι άνθρωποι γεννιούνται ελεύθεροι", "και ίσοι στην αξιοπρέπεια και τα δικαιώματα."]),
 "hebrew": ("cp1255", ["כל בני האדם נולדו בני חורין", "ושווים בערכם ובזכויותיהם. שלום, חברים!"]),
 "arabic": ("cp1256", ["يولد جميع الناس أحرارا متساوين", "في الكرامة والحقوق. مرحبا، كيف حالك اليوم؟"]),
 "thai": ("cp874", ["มนุษย์ทั้งหลายเกิดมามีอิสระ", "และเสมอภาคกันในเกียรติศักดิ์ สวัสดีครับ"]),
 "chinese_simplified": ("cp936", ["人人生而自由，在尊严和权利上一律平等。", "他们赋有理性和良心，你好吗？"]),
 "chinese_traditional": ("cp950", ["人人生而自由，在尊嚴和權利上一律平等。", "他們賦有理性和良心，你好嗎？"]),
 "japanese": ("cp932", ["すべての人間は、生まれながらにして自由であり、", "尊厳と権利について平等です。カメラはどこ？"]),
 "korean": ("cp949", ["모든 인간은 태어날 때부터 자유로우며", "그 존엄과 권리에 있어 동등하다. 안녕하세요?"]),
 "hindi_utf8": ("utf-8", ["सभी मनुष्यों को गौरव और अधिकारों", "के मामले में जन्मजात स्वतन्त्रता"]),
 "mixed_utf8_bom": ("utf-8-sig", ["Hello, 世界, мир, عالم", "♪ La la 노래 ♪"]),
 "chinese_utf16le_bom": ("utf-16", ["人人生而自由", "你好 😀"]),
 "arabic_utf16be": ("utf-16-be", ["يولد جميع الناس", "مرحبا"]),
 "french_utf16le": ("utf-16-le", ["Où est-ce ?", "Là-bas"]),
}
same = {"cp936": {"cp936"}, "cp1252": {"cp1252"}}
enc_cases = []
for name, (enc, lines) in T.items():
    # Six cues, with the messy details real files have.
    cues = [lines[0], "\n".join(lines), "<i>" + lines[1] + "</i>", "{\\an8}" + lines[0], "- " + lines[0] + "\n- " + lines[1], lines[1]]
    srt = "".join(f"{i+1}\r\n00:00:{2*i+1:02},500 --> 00:00:{2*i+3:02},000\r\n" + c.replace("\n", "\r\n") + "\r\n\r\n" for i, c in enumerate(cues))
    (OUT / f"{name}.srt").write_bytes(srt.encode(enc))
    clean = [c.replace("<i>", "").replace("</i>", "").replace("{\\an8}", "") for c in cues]
    norm = {"utf-8-sig": "utf-8", "utf-16": "utf-16le", "utf-16-be": "utf-16be", "utf-16-le": "utf-16le"}.get(enc, enc)
    enc_cases.append({"file": f"{name}.srt", "enc": norm, "texts": clean})

shaper = arabic_reshaper.ArabicReshaper({"delete_harakat": False, "support_ligatures": True, "use_unshaped_instead_of_isolated": False,
    "ARABIC LIGATURE LAM WITH ALEF": True, **{k: False for k in ("ARABIC LIGATURE ALLAH", "ARABIC LIGATURE BISMILLAH AR-RAHMAN AR-RAHEEM")}})
bidi_cases = []
for s in ["שלום עולם", "שלום, מה שלומך?", "פגישה בשעה 10:30 בבוקר", "אני גר ב-New York City כבר 12 שנים!", "(הערה) שלום", "- מה?", "مرحبا بالعالم",
          "لا إله إلا الله", "السلام عليكم، كيف حالك؟", "سعر iPhone 15 هو 3.5 مليون", "بنسبة 50% فقط", "הנחה של 50% היום", "2019-2021 שנים", "پدرم گفت چرا گچ ژاله", "الفيلم الثاني (2021)", "كتابٌ جميلٌ",
          "سنة ٢٠٢١ كانت", "Plain English 123", "أهلاً وسهلاً «صديقي»", "The word שלום means peace"]:
    letters = [unicodedata.bidirectional(c) for c in s]
    base = "R" if sum(b in ("R", "AL") for b in letters) > letters.count("L") else "L"
    bidi_cases.append({"input": s, "expected": get_display(shaper.reshape(s), base_dir=base)})
(OUT / "cases.json").write_text(json.dumps({"encodings": enc_cases, "bidi": bidi_cases}, ensure_ascii=False))
