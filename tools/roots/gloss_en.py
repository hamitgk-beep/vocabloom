"""English for the Turkish part meanings in the roots review (tools/roots/apply_root_review.py)."""
import re
HEADS = [('sıfat/isim yapan ek','adjective/noun suffix'),('isim/sıfat yapan ek','noun/adjective suffix'),('fiil/isim yapan ek','verb/noun suffix'),
 ('sıfat/fiil yapan ek','adjective/verb suffix'),('fiil/sıfat yapan ek','verb/adjective suffix'),
 ('sıfat yapan ek','adjective suffix'),('isim yapan ek','noun suffix'),('fiil yapan ek','verb suffix'),('ayrı anlamı yok','no meaning of its own'),
 ('küçültme eki','diminutive suffix'),('karşılaştırma eki','comparative suffix'),('kimyasal element adı yapan ek','chemical element suffix'),
 ('kişi yapan ek','person suffix'),('kısaltma sonu','end of a shortened word'),('sıfat/geçmiş zaman eki','adjective / past participle suffix'),
 ('şimdiki zaman ortacı/edat eki','present participle (preposition) suffix'),('isim eki','noun suffix')]
def en_of(tr, manual):
    if tr in manual: return manual[tr]
    for h, e in HEADS:
        if tr == h or tr.startswith(h + ' (') :
            return e
    return None
MANUAL = {
'almak (Latince capere) + sıfat eki: görev üstlenen':'to take (Latin capere) + adjective suffix: taking on duties',
'amino/amin grubu (kimyasal adlandırma)':'amine (chemical naming)',
'beslenme':'nutrition','bir, tek (Latince unus)':'one (Latin unus)','birleştirme, sentez':'putting together, synthesis',
'boynuz (Latince cornu)':'horn (Latin cornu)','cisim, gövde (Yunanca soma)':'body (Greek soma)','dalga':'wave',
'denge (Latince libra tartı)':'balance (Latin libra, scales)','el bakımı (Latince cura bakmak)':'care (Latin cura)',
'eğitim, bilgelik (Yunanca paideia)':'learning (Greek paideia)','fiil yapan gövde (elle işlemek)':'verb stem (to handle)',
'gitmek (Latince ire, circuitus "çevresinde dolaşma")':'to go (Latin ire; circuitus, a going around)',
'hareket edebilen':'able to move','inşaat ustası (Yunanca tekton)':'builder (Greek tekton)',
'isim/fiil yapan ek (alay)':'noun/verb suffix','isim/fiil yapan ek (gönüllü)':'noun/verb suffix',
'işlev, işleyiş':'function','kopya':'copy','koşmak, akmak':'to run, to flow','organizma, canlı varlık':'organism, living thing',
'rehin, teminat (Eski Fransızca)':'pledge (Old French gage)',
'taşımak (Latince ferre) + isim eki: çevreyi dolaşan çizgi':'to carry (Latin ferre) + noun suffix: the line carried around',
'uyum, armoni ile ilgili':'harmony','yapan kişi (Latince facere)':'one who does (Latin facere)','yapmak':'to make, to do',
'yapmak (Latince facere): kutsal kılmak':'to make (Latin facere): to make sacred',
'yapmak (Latince facere): yeterli kılmak':'to make (Latin facere): to make enough',
'yapmak, etmek (Latince facere kalıntısı)':'to do (from Latin facere)','yapılmış şey (Latince factum, facere "yapmak")':'thing made (Latin factum)',
'yasa, düzen bilimi (Yunanca nomos)':'law, rule (Greek nomos)','yaşam (Yunanca bios) + sıfat eki':'life (Greek bios) + adjective suffix',
'yürüten, yapan (Latince gerere)':'waging, carrying on (Latin gerere)','ölçme bilimi (Yunanca metron)':'measuring (Greek metron)',
"ölçü birimi (metre'nin yüzde biri)":'unit of measure (metre)','ısıyla ilgili':'of heat',
}
