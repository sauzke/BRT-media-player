#!/usr/bin/env python3
"""Generate app/data: character tables, encoding-detection profiles, Arabic letter forms."""
import json, math, struct, unicodedata
from collections import Counter
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "app" / "data"

# Double-byte code pages: 2 big-endian bytes per cell, lead 81-FE x trail 40-FE.
for name in ("cp936", "cp950", "cp932", "cp949"):
    cells = bytearray()
    for lead in range(0x81, 0xFF):
        for trail in range(0x40, 0xFF):
            try:
                text = bytes((lead, trail)).decode(name)
                cp = ord(text) if len(text) == 1 else 0xFFFD
            except UnicodeDecodeError:
                cp = 0xFFFD
            cells += struct.pack(">H", cp)
    (OUT / f"{name}.bin").write_bytes(cells)

# Everyday dialogue per language: only letter frequencies matter.
SAMPLES = {
    "cp1252": [
        "Où étais-tu passé hier soir ? Je t'ai cherché partout, même à côté de la forêt. Ça va être une très belle journée, voilà le déjeuner. Je préfère être là où ça s'arrête, à l'hôpital. Désolé, c'était écrit.",
        "¿Dónde estabas anoche? Mañana será otro día, señor. ¡Qué rápido creció el niño! No sé qué pasó aquí, pero él está más allá del corazón. Así es, también vendrá después. ¡Cuidado! Ningún año fue fácil.",
        "Wo warst du gestern? Ich möchte früh nach Hause gehen, bevor es zu spät für uns ist. Das heißt, wir müssen größere Türen öffnen. Schöne Grüße, mein Mädchen, natürlich können wir das übernehmen.",
        "Não sei o que aconteceu, mas amanhã você verá. O coração não é uma máquina, então vocês estão à espera da solução. Também há três irmãos lá, atrás do avião. É só isso, até já, obrigação.",
        "Var är du någonstans? Jag måste gå hem för att äta något på kvällen. Det är så här, hör på mig. Få se, över ån. På lørdag må vi også få være der når det går, så kjører vi. Æblet er rødt på gården, må jeg få et?",
        "Perché non è più così? La città è già là, può darsi che sarà meglio. Hvar varst þú í gær? Það er ekki satt, ég veit það ekki. Við förum heim á morgun. Hyvää yötä, tämä on täällä, mitä sä täällä teet, älä mene.",
    ],
    "cp1250": [
        "Gdzie byłeś wczoraj? Nie mogę tego zrobić, bo się boję. Proszę, zostań ze mną, już późno. Chcę wiedzieć, co się dzieje, żeby móc ci pomóc. Są tutaj, właśnie przyszła też moja żona. Dziękuję, że jesteś, będę później. Idź już, źle śpię.",
        "Kde jsi byl včera? Nemůžu to udělat, protože se bojím. Prosím tě, zůstaň se mnou, už je příliš pozdě. Chci vědět, co se děje, abych ti mohl pomoct. Řekni mi něco, příště přijdu dřív. Že jo? Dobře, děkuji, všechno je v pořádku.",
        "Hol voltál tegnap? Nem tudom megcsinálni, mert félek. Kérlek, maradj velem, már késő van. Tudni akarom, mi történik, hogy segíthessek. Ő is itt van, nőttek az erdők. Köszönöm, hogy eljöttél, később jövök. Húszezer fű, gyűrű, időnk.",
        "Gdje si bio jučer? Ne mogu to učiniti jer se bojim. Molim te, ostani sa mnom, već je kasno. Želim znati što se događa. Moraš doći noćas, možeš li? Hoću, čekaj me. Šta češ, kaže on, još nešto, đavo.",
        "Unde ai fost aseară? Nu pot să fac asta pentru că mi-e frică. Te rog, rămâi cu mine, e târziu. Vreau să știu ce se întâmplă ca să te pot ajuta. Mulțumesc că ai venit, şi eu ţin la tine, când vrei să plecăm, împreună.".replace("ș", "ş").replace("ț", "ţ"),
    ],
    "cp1254": ["Dün neredeydin? Bunu yapamam çünkü korkuyorum. Lütfen benimle kal, artık çok geç oldu. Ne olduğunu bilmek istiyorum ki sana yardım edebileyim. Teşekkür ederim, geldiğin için sağ ol, şimdi gidiyoruz. İşte bu, aşağıda, değil mi, kız kardeşim? Hayır, hiçbir şey yanlış değil."],
    "cp1257": [
        "Kur tu buvai vakar? Negaliu to padaryti, nes bijau. Prašau, pasilik su manimi, jau vėlu. Noriu žinoti, kas čia vyksta, kad galėčiau tau padėti. Ačiū, kad atėjai, aš grįšiu vėliau, būk čia. Mūsų žmonės įeina į namą.",
        "Kur tu biji vakar? Es nevaru to izdarīt, jo man ir bail. Lūdzu, paliec ar mani, ir jau vēls. Es gribu zināt, kas šeit notiek, lai varētu tev palīdzēt. Paldies, ka atnāci, būšu vēlāk. Viņš teica, ka mēs visi esam šķīrušies.",
    ],
    "cp1251": [
        "Где ты был вчера? Я не могу этого сделать, потому что боюсь. Пожалуйста, останься со мной, уже слишком поздно. Я хочу знать, что происходит, чтобы помочь тебе. Спасибо, что пришёл. Нет, всё хорошо, это просто такая жизнь. Она сказала, что вернётся.",
        "Де ти був учора? Я не можу цього зробити, бо боюся. Будь ласка, залишся зі мною, вже надто пізно. Я хочу знати, що відбувається, щоб допомогти тобі. Дякую, що прийшов. Ні, все гаразд, це просто її життя є таке.",
        "Къде беше вчера? Не мога да го направя, защото ме е страх. Моля те, остани с мен, вече е твърде късно. Искам да знам какво става, за да ти помогна. Благодаря, че дойде. Где си био јуче? Не могу то да урадим јер се бојим, љубави, већ је касно, њему ћеш рећи.",
    ],
    "koi8_r": ["Где ты был вчера? Я не могу этого сделать, потому что боюсь. Пожалуйста, останься со мной, уже слишком поздно. Я хочу знать, что происходит, чтобы помочь тебе. Спасибо, что пришёл. Нет, всё хорошо, это просто такая жизнь. Она сказала, что вернётся."],
    "cp1253": ["Πού ήσουν χθες; Δεν μπορώ να το κάνω γιατί φοβάμαι. Σε παρακαλώ, μείνε μαζί μου, είναι ήδη αργά. Θέλω να μάθω τι συμβαίνει για να σε βοηθήσω. Ευχαριστώ που ήρθες. Όχι, όλα είναι καλά, έτσι είναι η ζωή. Είπε ότι θα γυρίσει αύριο το πρωί."],
    "cp1255": ["איפה היית אתמול? אני לא יכול לעשות את זה כי אני מפחד. בבקשה תישאר איתי, כבר מאוחר מדי. אני רוצה לדעת מה קורה כדי שאוכל לעזור לך. תודה שבאת. לא, הכול בסדר, אלה החיים. היא אמרה שהיא תחזור מחר בבוקר."],
    "cp1256": [
        "أين كنت البارحة؟ لا أستطيع أن أفعل ذلك لأنني خائف. أرجوك ابق معي، لقد تأخر الوقت كثيرا. أريد أن أعرف ماذا يحدث حتى أساعدك. شكرا لأنك جئت. لا، كل شيء على ما يرام، هذه هي الحياة. قالت إنها ستعود غدا في الصباح.",
        "دیشب کجا بودی؟ من نمی توانم این کار را بکنم چون می ترسم. لطفا با من بمان، خیلی دیر شده است. می خواهم بدانم چه خبر است تا به تو کمک کنم. ممنون که آمدی، پدرم گفت.".replace("ی", "ي"),
    ],
    "cp874": ["เมื่อวานคุณไปไหนมา ฉันทำแบบนั้นไม่ได้เพราะฉันกลัว ได้โปรดอยู่กับฉันเถอะ มันสายเกินไปแล้ว ฉันอยากรู้ว่าเกิดอะไรขึ้นจะได้ช่วยคุณ ขอบคุณที่มา ไม่ ทุกอย่างเรียบร้อยดี ชีวิตก็เป็นแบบนี้ เธอบอกว่าจะกลับมาพรุ่งนี้เช้า"],
    "cp1258": [unicodedata.normalize("NFC", "Hôm qua anh ở đâu? Em không thể làm điều đó vì em sợ. Xin hãy ở lại với em, đã quá muộn rồi. Tôi muốn biết chuyện gì đang xảy ra để giúp cô. Cảm ơn anh đã đến. Không, mọi thứ đều ổn, cuộc sống là như vậy.")],
}
# Windows-1258 stores most tones as separate combining marks.
def to_cp1258(text):
    out = bytearray()
    for ch in text:
        try:
            out += ch.encode("cp1258"); continue
        except UnicodeEncodeError:
            pass
        d = unicodedata.normalize("NFD", ch)
        tone = next(c for c in d if c in "\u0300\u0301\u0303\u0309\u0323")
        out += unicodedata.normalize("NFC", d.replace(tone, "")).encode("cp1258") + tone.encode("cp1258")
    return bytes(out)

LATIN = {"cp1252", "cp1250", "cp1254", "cp1257", "cp1258"}
single, profiles = bytearray(), []
for enc, texts in SAMPLES.items():
    for b in range(0x80, 0x100):
        try:
            cp = ord(bytes((b,)).decode(enc))
        except UnicodeDecodeError:
            cp = 0xFFFD
        single += struct.pack(">H", cp)
    for text in texts:
        raw = to_cp1258(text) if enc == "cp1258" else text.encode(enc, "ignore")
        # A little weight for capitals, which a short sample rarely contains.
        upper = text.upper() if enc != "cp1258" else text
        counts = Counter({b: n * 20 for b, n in Counter(x for x in raw if x >= 0x80).items()})
        counts.update(x for x in upper.encode(enc, "ignore") if x >= 0x80)
        total = sum(counts.values())
        # Unseen byte = strong evidence against, but never fatal.
        profiles.append({"enc": enc, "latin": enc in LATIN,
                         "cost": [round(-10 * math.log2(max(counts[b] / total, 0.0005))) for b in range(0x80, 0x100)]})
(OUT / "single.bin").write_bytes(single)
(OUT / "encodings.json").write_text(json.dumps({"single": list(SAMPLES), "profiles": profiles}, separators=(",", ":")))

# Arabic presentation forms: base -> [isolated, final, initial, medial], lam-alef separately.
forms, ligatures = {}, {}
slot = {"<isolated>": 0, "<final>": 1, "<initial>": 2, "<medial>": 3}
for cp in [*range(0xFB50, 0xFC00), *range(0xFE80, 0xFEFD)]:
    d = unicodedata.decomposition(chr(cp)).split()
    if len(d) == 2 and d[0] in slot:
        forms.setdefault(str(int(d[1], 16)), [0, 0, 0, 0])[slot[d[0]]] = cp
    elif len(d) == 3 and d[1] == "0644" and cp >= 0xFEF5:
        ligatures.setdefault(str(int(d[2], 16)), [0, 0])[slot[d[0]]] = cp
(OUT / "arabic.json").write_text(json.dumps({"forms": forms, "lam_alef": ligatures}, separators=(",", ":")))
print({p.name: p.stat().st_size for p in OUT.iterdir()}, len(forms), ligatures)
