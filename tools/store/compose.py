"""Microsoft Store promo images: each raw app screenshot (store_shots_test.dart)
on a brand background with a headline, and an enlarged detail.

Run after the screenshot test:
  python3 tools/store/compose.py            (reads store-shots/<lang>/, writes store-shots/final/<lang>/)
"""
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = sys.argv[1] if len(sys.argv) > 1 else 'store-shots'
FONTS = 'assets/fonts'
W, H = 1920, 1080

GOLD = (140, 94, 31)
GOLD_LIGHT = (214, 177, 108)
INK = (42, 34, 22)
D_TEXT = (242, 234, 219)
D_MUTED = (190, 176, 152)
L_MUTED = (111, 96, 76)


def font(name, size):
    return ImageFont.truetype(f'{FONTS}/{name}.ttf', size)


def gradient(c1, c2, glow):
    """Diagonal gradient with a soft gold glow behind the screenshot."""
    sw, sh = 96, 54
    g = Image.new('RGB', (sw, sh))
    px = g.load()
    for y in range(sh):
        for x in range(sw):
            t = x / sw * 0.6 + y / sh * 0.4
            px[x, y] = tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))
    g = g.resize((W, H), Image.BICUBIC)
    halo = Image.new('L', (W, H), 0)
    ImageDraw.Draw(halo).ellipse((900, 80, 1900, 1000), fill=255)
    halo = halo.filter(ImageFilter.GaussianBlur(220))
    g.paste(Image.new('RGB', (W, H), glow), (0, 0), halo.point(lambda v: int(v * 0.45)))
    return g


def rounded(im, r):
    m = Image.new('L', im.size, 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, im.size[0] - 1, im.size[1] - 1), r, fill=255)
    out = im.convert('RGBA')
    out.putalpha(m)
    return out


def shadow(canvas, box, r, blur, alpha, offset=(0, 18)):
    s = Image.new('L', (W, H), 0)
    x0, y0, x1, y1 = box
    ImageDraw.Draw(s).rounded_rectangle((x0 + offset[0], y0 + offset[1], x1 + offset[0], y1 + offset[1]), r, fill=alpha)
    s = s.filter(ImageFilter.GaussianBlur(blur))
    canvas.paste(Image.new('RGB', (W, H), (0, 0, 0)), (0, 0), s)


def wrap(draw, text, f, width):
    lines, cur = [], ''
    for w in text.split():
        t = (cur + ' ' + w).strip()
        if draw.textlength(t, font=f) <= width:
            cur = t
        else:
            lines.append(cur)
            cur = w
    lines.append(cur)
    return lines


def cursor(canvas, x, y, s=1.6):
    pts = [(0, 0), (0, 17), (4.5, 13), (7.5, 20), (10, 19), (7, 12.5), (12.5, 12.5)]
    pts = [(x + px * s, y + py * s) for px, py in pts]
    d = ImageDraw.Draw(canvas)
    d.polygon(pts, fill=(255, 255, 255), outline=(0, 0, 0))
    d.line(pts + [pts[0]], fill=(0, 0, 0), width=2)


def compose(lang, s, dark):
    src = Image.open(f'{ROOT}/{lang}/{s["src"]}.png').convert('RGB')
    if dark:
        canvas = gradient((23, 19, 15), (58, 40, 20), (120, 84, 32))
        head, body, eyebrow = D_TEXT, D_MUTED, GOLD_LIGHT
        mark = Image.open('assets/brand/wordmark-dark.png').convert('RGBA')
    else:
        canvas = gradient((250, 246, 238), (229, 211, 174), (214, 177, 108))
        head, body, eyebrow = INK, L_MUTED, GOLD
        mark = Image.open('assets/brand/wordmark-light.png').convert('RGBA')
    d = ImageDraw.Draw(canvas)

    # Screenshot in a window frame on the right.
    sw = 1180
    sh = round(src.height * sw / src.width)
    sx, sy = W - sw - 70, (H - sh) // 2 + 20
    shadow(canvas, (sx, sy, sx + sw, sy + sh), 18, 34, 150 if dark else 90)
    frame = rounded(src.resize((sw, sh), Image.LANCZOS), 16)
    canvas.paste(frame, (sx, sy), frame)
    d.rounded_rectangle((sx, sy, sx + sw - 1, sy + sh - 1), 16, outline=(255, 255, 255, 60) if dark else (200, 180, 140), width=2)

    # Enlarged detail over the frame.
    if 'zoom' in s:
        x0, y0, x1, y1 = s['zoom']
        k = s.get('k', 1.0)
        crop = src.crop((x0, y0, x1, y1))
        cw, ch = round((x1 - x0) * k), round((y1 - y0) * k)
        crop = crop.resize((cw, ch), Image.LANCZOS)
        if 'cursor' in s:
            cx, cy = s['cursor']
            cursor_layer = crop.copy()
            cursor(cursor_layer, (cx - x0) * k - 4, (cy - y0) * k - 2)
            crop = cursor_layer
        px, py = s['at']
        shadow(canvas, (px, py, px + cw, py + ch), 20, 30, 170)
        border = 6
        d.rounded_rectangle((px - border, py - border, px + cw + border, py + ch + border), 22, fill=GOLD_LIGHT)
        c = rounded(crop, 18)
        canvas.paste(c, (px, py), c)

    # Text column on the left.
    mh = 40
    mark = mark.resize((round(mark.width * mh / mark.height), mh), Image.LANCZOS)
    canvas.paste(mark, (96, 92), mark)
    tw = 500
    y = 300
    d.text((96, y), s['eyebrow'][lang].upper(), font=font('Inter-700', 22), fill=eyebrow, spacing=4)
    y += 50
    hf = font('Literata-700', 56)
    for line in wrap(d, s['title'][lang], hf, tw):
        d.text((96, y), line, font=hf, fill=head)
        y += 68
    y += 18
    bf = font('Inter-500', 26)
    for line in wrap(d, s['sub'][lang], bf, tw):
        d.text((96, y), line, font=bf, fill=body)
        y += 40
    d.rectangle((96, y + 28, 96 + 72, y + 32), fill=eyebrow)
    return canvas


def slides(lang):
    hover = json.load(open(f'{ROOT}/{lang}/10_hover.json'))
    fh = f'{ROOT}/{lang}/09_filters.json'
    fhover = json.load(open(fh)) if os.path.exists(fh) else None
    return [
        dict(src='10_hover', eyebrow={'tr': 'Fareyle üzerine gel', 'en': 'Just point at it'},
             title={'tr': 'Kelimenin anlamı anında belirsin', 'en': 'See the meaning as you point'},
             sub={'tr': 'Okumayı bölmeden: fareyle bir kelimenin üzerine gel, Türkçesi hemen çıksın.',
                  'en': 'No need to stop reading: point at a word and its Turkish appears.'},
             zoom=(590, 548, 1330, 750), k=1.0, at=(640, 770), cursor=(hover['x'], hover['y'])),
        dict(src='01_reader_word', eyebrow={'tr': 'Tek dokunuş', 'en': 'One tap'},
             title={'tr': 'Bu cümledeki anlamı, Türkçesiyle', 'en': 'The meaning in this very sentence'},
             sub={'tr': 'Doğru anlam, cümlenin Türkçesi, okunuşu ve kelimenin kökü aynı panelde.',
                  'en': 'The right sense, the sentence in Turkish, pronunciation and word roots in one panel.'},
             zoom=(1436, 30, 1892, 600), k=0.92, at=(640, 300)),
        dict(src='09_filters', eyebrow={'tr': 'Renkli filtreler', 'en': 'Colour filters'},
             title={'tr': 'Kalıpları ve gramer yapılarını renklerle gör', 'en': 'Spot phrases and grammar in colour'},
             sub={'tr': 'Phrasal verb, deyim, eşdizim ve zamanlar kendi rengiyle işaretlenir; üzerine gelince anlamı görünür.',
                  'en': 'Phrasal verbs, idioms, collocations and tenses are underlined in colour; point at one to see its meaning.'},
             zoom=(430, 0, 1170, 340), k=0.95, at=(640, 610), **({'cursor': (fhover['x'], fhover['y'])} if fhover else {})),
        dict(src='02_sentence', eyebrow={'tr': 'Cümle analizi', 'en': 'Sentence breakdown'},
             title={'tr': 'Her cümleyi Türkçesiyle çöz', 'en': 'Understand every sentence'},
             sub={'tr': 'Çevrimdışı çeviri, zamanlar, yapılar ve cümledeki kalıplar bir arada.',
                  'en': 'Offline translation, tenses, structures and expressions together.'},
             zoom=(24, 70, 490, 330), k=1.0, at=(640, 660)),
        dict(src='08_free_books', zoom=(760, 110, 1392, 680), k=0.75, at=(640, 560), eyebrow={'tr': 'Ücretsiz kitaplar', 'en': 'Free books'},
             title={'tr': "100'den fazla ücretsiz kitapla başla", 'en': 'Start with 100+ free books'},
             sub={'tr': 'Resimli çocuk kitaplarından klasik romanlara, A1’den C1’e seviyene uygun.',
                  'en': 'From picture books to classic novels, sorted by level from A1 to C1.'}),
        dict(src='06_review', zoom=(700, 320, 1220, 1010), k=0.72, at=(640, 500), eyebrow={'tr': 'Akıllı tekrar', 'en': 'Smart review'},
             title={'tr': 'Kelimeleri okuduğun cümleyle tekrar et', 'en': 'Review words in the sentence you read'},
             sub={'tr': 'Her kelime kitaptaki cümlesiyle karşına gelir; doğru zamanda tekrar edersin.',
                  'en': 'Each word comes back with its sentence from the book, right when you need it.'}),
        dict(src='04_dictionary', zoom=(1430, 10, 1910, 560), k=0.85, at=(640, 520), eyebrow={'tr': 'Sözlük', 'en': 'Dictionary'},
             title={'tr': 'İnternetsiz İngilizce–Türkçe sözlük', 'en': 'Offline English–Turkish dictionary'},
             sub={'tr': 'Anlamlar, örnek cümleler, fiil halleri ve deyimler; internet olmadan da çalışır.',
                  'en': 'Meanings, examples, verb forms and idioms, even without internet.'}),
        dict(src='05_my_words', zoom=(250, 240, 1250, 500), k=0.75, at=(640, 780), eyebrow={'tr': 'Kelimelerim', 'en': 'My words'},
             title={'tr': 'Topladığın her kelime cümlesiyle saklanır', 'en': 'Every word you collect, with its sentence'},
             sub={'tr': 'Öğreneceğin ve öğrendiğin kelimeler, geldikleri kitapla birlikte.',
                  'en': 'Words to learn and words learned, together with the book they came from.'}),
        dict(src='07_grammar', zoom=(730, 60, 1430, 560), k=0.75, at=(640, 620), eyebrow={'tr': 'Gramer', 'en': 'Grammar'},
             title={'tr': 'Gramer konuları, alıştırmalarla', 'en': 'Grammar lessons with practice'},
             sub={'tr': 'Kısa Türkçe anlatımlar ve binlerce örnek cümleyle, seviyene göre.',
                  'en': 'Short explanations and thousands of practice sentences, by level.'}),
        dict(src='03_library', eyebrow={'tr': 'Kitaplığım', 'en': 'My library'},
             title={'tr': 'Kitapların ve günlük hedefin', 'en': 'Your books and daily goal'},
             sub={'tr': 'Kendi kitaplarını ekle, kaldığın yerden devam et, her gün ilerle.',
                  'en': 'Add your own books, pick up where you left off, and keep a daily streak.'}),
    ]


if __name__ == '__main__':
    for lang in ['tr', 'en']:
        out = f'{ROOT}/final/{lang}'
        os.makedirs(out, exist_ok=True)
        for i, s in enumerate(slides(lang)):
            compose(lang, s, dark=i % 2 == 0).save(f'{out}/{i + 1:02d}_{s["src"][3:]}.png', optimize=True)
            print(f'{out}/{i + 1:02d}_{s["src"][3:]}.png')
