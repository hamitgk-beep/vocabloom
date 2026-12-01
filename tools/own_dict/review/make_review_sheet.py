"""Review workbook for Hamit from the Wiktionary check (wiktionary_check.py output):
"Şüpheli" (flagged senses), "Belirsiz" (no Wiktionary Turkish either way, most
frequent words first, about [limit] rows) and "Eksik" (Wiktionary senses with
Turkish that no draft sense covers). Names ("John, Yahya") are left out.

  python3 tools/own_dict/review/make_review_sheet.py <check.jsonl> <out.xlsx> [skip_words] [limit] [part]
skip_words: words of earlier parts to skip (number of "Belirsiz" words already sent).
part: the part's name in the title ("Parti 2").
verdicts: the draft senses listed in "Belirsiz" ("unknown"; words past the first
5,000 have no Wiktionary marks in the app, so all their senses are listed: "agree,unknown"). Senses Hamit already decided
are left out by wiktionary_check.py. The columns are the ones Hamit added to
parti 1 (example Turkish, a proposed new example, an editor note), which
apply_review.py reads.
"""
import json
import sys

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.worksheet.datavalidation import DataValidation


def name(s):
    return s['pos'] == 'özel isim' or str(s['tr'])[:1].isupper()


def main(src, out, skip=0, limit=600, part='', verdicts=('unknown',)):
    rows = [json.loads(l) for l in open(src, encoding='utf-8')]
    fl = [[r['w'], s['i'] + 1, s['pos'], s['tr'], s['en'], s['ex'], '; '.join(s['why']), '', '', s.get('ex_tr', ''), '', '', '']
          for r in rows for s in r['senses'] if s['v'] == 'flag']
    un, words, seen = [], [], 0
    for r in rows:
        u = [s for s in r['senses'] if s['v'] in verdicts and not name(s)]
        if not u:
            continue
        seen += 1
        if seen <= skip:
            continue
        words.append(r['w'])
        un += [[r['w'], s['i'] + 1, s['pos'], s['tr'], s['en'], s['ex'], '', '', s.get('ex_tr', ''), '', '', ''] for s in u]
        if len(un) >= limit:
            break
    ws_ = set(words)
    # A part's flagged senses are those of its own words; the first part also
    # gets the flagged words that have nothing else to review.
    listed = {r['w'] for r in rows if any(s['v'] in verdicts and not name(s) for s in r['senses'])}
    fl = [f for f in fl if f[0] in ws_ or (not skip and f[0] not in listed)]
    mi = [[r['w'], m['pos'], m['g'], ', '.join(m['tr']), '', '', '', '', ''] for r in rows if r['w'] in ws_ for m in r['missing']]

    wb = Workbook()
    ws = wb.active
    ws.title = 'Nasıl doldurulur'
    for line in [f'Storilex sözlük incelemesi{" – " + part if part else ""}: {len(words)} kelime ({words[0]} … {words[-1]})', '',
                 'Her satır, kendi sözlüğümüzdeki bir yapay zekâ taslak anlamı.',
                 '"Karar" sütunundan birini seçin: Doğru / Yanlış / Düzelt.',
                 'Düzelt seçerseniz doğru Türkçeyi "Doğru Türkçe" sütununa yazın.',
                 'Doğru dedikleriniz uygulamada sizin onayınızla (en güvenilir) gösterilir; Yanlış dedikleriniz kaldırılır.',
                 'Boş bıraktığınız satırlar olduğu gibi kalır (taslak).',
                 'Örnek cümlenin Türkçesini düzeltebilir, yeni bir örnek önerebilir, "Editör notu"na not yazabilirsiniz.', '',
                 f'1) Şüpheli ({len(fl)}): eskimiş, kaba, bozuk yazılmış ya da Türkçede neredeyse kullanılmayan kelime içeren anlamlar.',
                 f'2) Belirsiz ({len(un)}): Wiktionary\'de karşılığı bulunmayan anlamlar, {len(words)} kelime.',
                 f'3) Eksik ({len(mi)}): Wiktionary\'de olup bizde olmayan anlamlar. "Ekle" derseniz eklerim.', '',
                 'Kelimelerin bütün taslak anlamları bu dosyada (Wiktionary ile uyuşanlar dahil).' if 'agree' in verdicts else
                 'Wiktionary ile uyuşan anlamlar bu dosyada yok: uygulamada "Wiktionary ile uyumlu" etiketiyle öne çıkıyorlar.']:
        ws.append([line])
    ws['A1'].font = Font(bold=True, size=14)
    ws.column_dimensions['A'].width = 110
    hdr, fill = Font(bold=True, color='FFFFFF'), PatternFill('solid', fgColor='7A5C2E')

    def sheet(title, cols, data, choices, widths):
        w = wb.create_sheet(title)
        w.append(cols)
        for c in w[1]:
            c.font, c.fill, c.alignment = hdr, fill, Alignment(wrap_text=True)
        for d in data:
            w.append(d)
        dv = DataValidation(type='list', formula1='"' + ','.join(choices) + '"', allow_blank=True)
        w.add_data_validation(dv)
        col = chr(65 + cols.index('Karar'))
        dv.add(f'{col}2:{col}{max(2, len(data) + 1)}')
        for i, x in enumerate(widths):
            w.column_dimensions[chr(65 + i)].width = x
        w.freeze_panes = 'B2'

    base = ['Kelime', 'Sıra', 'Tür', 'Taslak Türkçe', 'İngilizce tanım', 'Örnek cümle']
    if fl:
        sheet('Şüpheli', base + ['Neden şüpheli', 'Karar', 'Doğru Türkçe', 'Örnek cümle Türkçesi (kaynak)', 'Önerilen yeni İngilizce örnek', 'Önerilen örnek Türkçesi', 'Editör notu'], fl, ['Doğru', 'Yanlış', 'Düzelt'],
              [14, 6, 10, 30, 40, 40, 34, 10, 30, 40, 40, 40, 30])
    sheet('Belirsiz', base + ['Karar', 'Doğru Türkçe', 'Örnek cümle Türkçesi (kaynak)', 'Önerilen yeni İngilizce örnek', 'Önerilen örnek Türkçesi', 'Editör notu'], un, ['Doğru', 'Yanlış', 'Düzelt'],
          [14, 6, 10, 30, 40, 40, 10, 30, 40, 40, 40, 30])
    sheet('Eksik', ['Kelime', 'Tür (İngilizce)', 'Wiktionary anlamı', 'Wiktionary Türkçesi', 'Karar', 'Türkçe (isterseniz düzeltin)',
                    'Yeni İngilizce örnek', 'Örnek cümle Türkçesi', 'Editör notu'],
          mi, ['Ekle', 'Ekleme'], [14, 10, 60, 30, 10, 30, 40, 40, 30])
    wb.save(out)
    print('flag', len(fl), 'unknown', len(un), 'words', len(words), 'missing', len(mi))


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 0, int(sys.argv[4]) if len(sys.argv) > 4 else 600,
         sys.argv[5] if len(sys.argv) > 5 else '',
         tuple(sys.argv[6].split(',')) if len(sys.argv) > 6 else ('unknown',))
