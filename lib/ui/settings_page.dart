import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ads/ads.dart';
import '../app_state.dart';
import '../l10n.dart';
import '../mt/offline_mt.dart';
import 'offline_mt_page.dart';
import '../online/ai_service.dart';
import '../online/distribution.dart';
import '../online/update_check.dart';
import 'update_prompt.dart';
import '../tts/speech.dart';
import '../tts/voice_ui.dart';
import 'key_guide.dart';
import 'reading_sheet.dart';
import 'theme.dart';

// Settings: a short main list in groups. Items with a few fixed choices use a
// drop-down on the row itself; bigger topics open their own page.

String _versionLabel() => appBuild == 0 ? L('Geliştirme derlemesi', 'Development build') : L('Sürüm ${appVersion.isEmpty ? '1.0' : appVersion}', 'Version ${appVersion.isEmpty ? '1.0' : appVersion}');

class SettingsPage extends StatelessWidget {
  final AppState app;
  const SettingsPage({super.key, required this.app});

  void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final provider = AiSettings.active(app.user)?.provider;
        final meaning = app.showTr && app.showEn ? 'both' : (app.showEn ? 'en' : 'tr');
        return Scaffold(
          appBar: AppBar(toolbarHeight: 68, title: Text(L('Ayarlar', 'Settings'), style: theme.textTheme.headlineSmall)),
          body: _SettingsList(children: [
            // Grouped the way phone and desktop settings usually are:
            // Appearance, Language, Learning, About.
            SettingsGroup(title: L('Görünüm', 'Appearance'), children: [
              SettingsDropdownTile<ThemeMode>(
                key: const ValueKey('setting-theme'),
                icon: Icons.contrast_rounded,
                color: const Color(0xFF7C3AED),
                title: L('Tema', 'Theme'),
                value: app.themeMode == ThemeMode.dark ? ThemeMode.dark : ThemeMode.light,
                items: {ThemeMode.light: L('Açık', 'Light'), ThemeMode.dark: L('Koyu', 'Dark')},
                onChanged: app.setTheme,
              ),
              SettingsNavTile(
                key: const ValueKey('settings-reading'),
                icon: Icons.text_fields_rounded,
                color: Brand.gold,
                title: L('Yazı ve sayfa', 'Text and page'),
                subtitle: '${app.fontSize.round()} pt · ${app.lineHeight.toStringAsFixed(1)} · ${switch (app.paper) {
                  'sepia' => L('Sepya', 'Sepia'),
                  _ => L('Beyaz', 'White'),
                }}',
                onTap: () => showReadingSheet(context, app),
              ),
              _ReadingPreview(app: app),
            ]),
            // Banner below the first group (mobile only).
            const AdSlot(margin: EdgeInsets.only(top: 14)),
            SettingsGroup(title: L('Dil', 'Language'), children: [
              SettingsDropdownTile<String>(
                key: const ValueKey('setting-app-lang'),
                icon: Icons.language_rounded,
                color: const Color(0xFF2563EB),
                title: L('Uygulama dili', 'App language'),
                subtitle: L('Menüler ve düğmeler', 'Menus and buttons'),
                value: uiEnglish ? 'en' : 'tr',
                items: const {'tr': 'Türkçe', 'en': 'English'},
                onChanged: app.setAppLanguage,
              ),
              SettingsDropdownTile<String>(
                key: const ValueKey('setting-native'),
                icon: Icons.person_outline_rounded,
                color: const Color(0xFF2563EB),
                title: L('Ana dil', 'Native language'),
                subtitle: L('Kelime anlamları bu dilde', 'Word meanings are given in it'),
                value: app.nativeLang,
                items: {'tr': L('Türkçe', 'Turkish'), 'en': L('İngilizce', 'English')},
                onChanged: (v) => app.setLanguages(native: v),
              ),
              if (app.trEn != null)
                SettingsDropdownTile<String>(
                  key: const ValueKey('setting-learn'),
                  icon: Icons.school_outlined,
                  color: const Color(0xFFDB2777),
                  title: L('Öğrenilen dil', 'Learning language'),
                  subtitle: L('Okuduğun kitapların dili', 'The language of your books'),
                  value: app.learnLang,
                  items: {'en': L('İngilizce', 'English'), 'tr': L('Türkçe', 'Turkish')},
                  onChanged: (v) => app.setLanguages(learn: v),
                ),
              if (!app.learnTurkish)
                SettingsDropdownTile<String>(
                  icon: Icons.translate_rounded,
                  color: const Color(0xFF0E9F6E),
                  title: L('Anlam dili', 'Meaning language'),
                  subtitle: L('Kelime panelinde', 'In the word panel'),
                  value: meaning,
                  items: {'tr': L('Türkçe', 'Turkish'), 'en': L('İngilizce', 'English'), 'both': L('İkisi birden', 'Both')},
                  onChanged: (v) => app.setLang(tr: v != 'en', en: v != 'tr'),
                ),
            ]),
            SettingsGroup(title: L('Öğrenme', 'Learning'), children: [
              ListenableBuilder(
                listenable: Speech.instance,
                builder: (context, _) {
                  final s = Speech.instance;
                  return SettingsNavTile(
                    icon: Icons.record_voice_over_rounded,
                    color: const Color(0xFFE0752D),
                    title: L('Sesli okuma', 'Read aloud'),
                    subtitle: !Speech.supported
                        ? L('Bu cihazda desteklenmiyor', 'Not supported on this device')
                        : s.ready
                            ? '${s.voice.name} · ${s.speed.toStringAsFixed(2)}×'
                            : L('Ses paketi indirilmedi', 'Voice pack not downloaded'),
                    onTap: () => _push(context, const VoiceSettingsPage()),
                  );
                },
              ),
              if (OfflineMt.platformSupported)
                ListenableBuilder(
                  listenable: OfflineMt.instance,
                  builder: (context, _) {
                    final mt = OfflineMt.instance;
                    return SettingsNavTile(
                      key: const ValueKey('settings-offline-mt'),
                      icon: Icons.translate_rounded,
                      color: const Color(0xFF0E9F6E),
                      title: L('Çevrimdışı çeviri', 'Offline translation'),
                      subtitle: mt.active(app.user)
                          ? L('Açık · OPUS-MT', 'On · OPUS-MT')
                          : mt.installed
                              ? L('Kapalı · model indirili', 'Off · model downloaded')
                              : L('Kapalı · isteğe bağlı indirme', 'Off · optional download'),
                      onTap: () => _push(context, OfflineMtPage(app: app)),
                    );
                  },
                ),
              SettingsNavTile(
                key: const ValueKey('settings-ai'),
                icon: Icons.auto_awesome_rounded,
                color: const Color(0xFF0891B2),
                title: L('Yapay zekâ servisi', 'AI service'),
                subtitle: provider == null ? L('Bağlı değil · kendi anahtarınla çalışır', 'Not connected · works with your own key') : L('${provider.name} bağlı', '${provider.name} connected'),
                onTap: () => _push(context, AiServicePage(app: app)),
              ),
              Builder(builder: (context) {
                final n = app.user.senseFeedbackCount();
                return SettingsNavTile(
                  key: const ValueKey('settings-sense-feedback'),
                  icon: Icons.flag_outlined,
                  color: const Color(0xFFDC2626),
                  title: L('Yanlış anlam bildirimleri', 'Wrong meaning reports'),
                  subtitle: n == 0
                      ? L('"Anlam yanlış" bildirimin yok', 'No "wrong meaning" reports')
                      : L('$n bildirim · dışa aktar', '$n reports · export'),
                  onTap: () => _exportSenseFeedback(context, app),
                );
              }),
            ]),
            SettingsGroup(title: L('Hakkında', 'About'), children: [
              SettingsNavTile(
                icon: Icons.info_outline_rounded,
                color: Brand.gold,
                title: L('Storilex hakkında', 'About Storilex'),
                subtitle: _versionLabel(),
                onTap: () => _push(context, const AboutPage()),
              ),
              SettingsNavTile(
                icon: Icons.shield_outlined,
                color: const Color(0xFF475569),
                title: L('Gizlilik ve lisanslar', 'Privacy and licenses'),
                subtitle: L('Verilerin yalnızca bu cihazda', 'Your data stays on this device'),
                onTap: () => _push(context, const LicensesPage()),
              ),
              SettingsNavTile(
                key: const ValueKey('settings-privacy-policy'),
                icon: Icons.policy_outlined,
                color: const Color(0xFF475569),
                title: L('Gizlilik politikası', 'Privacy policy'),
                subtitle: 'storilex.github.io/privacy',
                onTap: () => _openLink(context, Uri.parse(privacyPolicyUrl)),
              ),
              SettingsNavTile(
                key: const ValueKey('settings-contact'),
                icon: Icons.mail_outline_rounded,
                color: Brand.gold,
                title: L('Bize yaz', 'Contact us'),
                subtitle: supportEmail,
                onTap: () => _openLink(context, Uri(scheme: 'mailto', path: supportEmail, query: 'subject=Storilex')),
              ),
              if (rateAppUri() case final rate?)
                SettingsNavTile(
                  key: const ValueKey('settings-rate'),
                  icon: Icons.star_outline_rounded,
                  color: Brand.gold,
                  title: L('Uygulamayı değerlendir', 'Rate the app'),
                  subtitle: L('Yorumun Storilex\'i geliştirmemize yardım eder', 'Your review helps us improve Storilex'),
                  onTap: () => _openLink(context, rate),
                ),
            ]),
          ]),
        );
      },
    );
  }
}

/// Opens a web page, the mail app or a store page; says so when nothing can open it.
Future<void> _openLink(BuildContext context, Uri uri) async {
  final m = ScaffoldMessenger.of(context);
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok) m.showSnackBar(SnackBar(content: Text(L('Açılamadı: $uri', 'Could not open: $uri'))));
}

/// Saves the "wrong meaning" reports as a TSV file (or copies them when the
/// device has no save dialog), for improving the dictionary.
Future<void> _exportSenseFeedback(BuildContext context, AppState app) async {
  final m = ScaffoldMessenger.of(context);
  if (app.user.senseFeedbackCount() == 0) {
    m.showSnackBar(SnackBar(content: Text(L('Henüz "Anlam yanlış" bildirimi yok.', 'No "wrong meaning" reports yet.'))));
    return;
  }
  final text = app.user.senseFeedbackTsv();
  try {
    final saved = await FilePicker.saveFile(
      dialogTitle: L('Anlam bildirimlerini kaydet', 'Save the meaning reports'),
      fileName: 'storilex-anlam-bildirimleri.tsv',
      bytes: Uint8List.fromList(utf8.encode(text)),
      mimeType: 'text/tab-separated-values',
    );
    if (saved != null) m.showSnackBar(SnackBar(content: Text(L('Bildirimler kaydedildi.', 'Reports saved.'))));
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    m.showSnackBar(SnackBar(content: Text(L('Dosya kaydedilemedi; bildirimler panoya kopyalandı.', 'Could not save a file; the reports were copied to the clipboard.'))));
  }
}

/// Book text for the reading preview, in the language being learned (it is
/// book content, so it does not follow the interface language).
const readingPreviewText = {
  'en': 'Every evening, as soon as the sun went down, old Martin climbed the narrow stairs of the lighthouse. He had been doing this for forty years.',
  'tr': 'Her akşam, güneş batar batmaz yaşlı Martin deniz fenerinin dar merdivenlerini tırmanırdı. Kırk yıldır bunu yapıyordu.',
};

/// A few lines of a book as the reader will show them: the page colour,
/// letters, size and line spacing chosen now (night shows the night page).
class _ReadingPreview extends StatelessWidget {
  final AppState app;
  const _ReadingPreview({required this.app});

  @override
  Widget build(BuildContext context) {
    final t = readerTheme(app, Theme.of(context));
    final paper = pageColor(app, Theme.of(context));
    final text = readingPreviewText[app.learnTurkish ? 'tr' : 'en']!;
    return Container(
      key: const ValueKey('reading-preview'),
      width: double.infinity,
      color: paper,
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
      child: Text(
        text,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: readingFont, fontSize: app.fontSize, height: app.lineHeight, color: t.colorScheme.onSurface),
      ),
    );
  }
}

// ------------------------------------------------------------------ building blocks

class _SettingsList extends StatelessWidget {
  final List<Widget> children;
  const _SettingsList({required this.children});

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: children),
        ),
      );
}

/// A titled group of rows in one rounded box.
class SettingsGroup extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const SettingsGroup({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(title),
      Material(
        color: cs.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: cs.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0) Divider(height: 1, indent: 64, color: cs.outlineVariant),
            c,
          ],
        ]),
      ),
    ]);
  }
}

class _IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _IconBadge(this.icon, this.color);

  // One calm gold badge for every row; [color] is kept for callers.
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(color: goldSoft(t), borderRadius: BorderRadius.circular(13)),
      child: Icon(icon, color: t.colorScheme.primary, size: 19),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  const _Row({required this.icon, required this.color, required this.title, this.subtitle, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(children: [
            _IconBadge(icon, color),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
              ]),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ]),
        ),
      ),
    );
  }
}

/// A row that opens its own page.
class SettingsNavTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  const SettingsNavTile({super.key, required this.icon, required this.color, required this.title, this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) => _Row(
        icon: icon,
        color: color,
        title: title,
        subtitle: subtitle,
        onTap: onTap,
        trailing: Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
      );
}

/// A row with an on/off switch.
class SettingsSwitchTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const SettingsSwitchTile({super.key, required this.icon, required this.color, required this.title, this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => _Row(
        icon: icon,
        color: color,
        title: title,
        subtitle: subtitle,
        onTap: () => onChanged(!value),
        trailing: Switch(value: value, onChanged: onChanged),
      );
}

/// A row with a drop-down of a few fixed choices.
class SettingsDropdownTile<T> extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  const SettingsDropdownTile(
      {super.key, required this.icon, required this.color, required this.title, this.subtitle, required this.value, required this.items, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Row(
      icon: icon,
      color: color,
      title: title,
      subtitle: subtitle,
      trailing: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          borderRadius: BorderRadius.circular(14),
          icon: Icon(Icons.expand_more_rounded, size: 20, color: theme.colorScheme.onSurfaceVariant),
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
          alignment: AlignmentDirectional.centerEnd,
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => v == null ? null : onChanged(v),
        ),
      ),
    );
  }
}

/// A plain sub-page with a title and a list body.
class _SubPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SubPage({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: _SettingsList(children: [const SizedBox(height: 8), ...children]),
      );
}

// ------------------------------------------------------------------ sub-pages

class VoiceSettingsPage extends StatelessWidget {
  const VoiceSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => _SubPage(title: L('Sesli okuma', 'Read aloud'), children: [
        Panel(children: const [VoiceSettings()]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(L('Sesler cihazında çalışır, internet gerekmez.', 'Voices run on your device and need no internet.'),
              style: Theme.of(context).textTheme.bodySmall),
        ),
      ]);
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _SubPage(title: L('Hakkında', 'About'), children: [
      Panel(children: [
        Row(children: [
          const BrandMark(size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Storilex', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text(_versionLabel(), style: theme.textTheme.bodySmall),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Text(
          L('Storilex ile okuduğun her kitap bir İngilizce dersine dönüşür: bilinmeyen kelimeler anında açıklanır, tekrar sistemiyle kalıcı hale gelir. Storilex, dil öğrenenlerin gelişimini desteklemek amacıyla tasarlanmış ve geliştirilmiştir.',
              'With Storilex, every book you read becomes an English lesson: unknown words are explained instantly and made permanent through spaced review. Storilex is designed and built to support language learners\' progress.'),
          style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
        ),
        const SizedBox(height: 12),
        Text(L('© 2026 Hamit Gök. Tüm hakları saklıdır.', '© 2026 Hamit Gök. All rights reserved.'), style: theme.textTheme.bodySmall),
        if (selfUpdates) ...[
          const SizedBox(height: 14),
          const CheckUpdateButton(),
        ],
      ]),
    ]);
  }
}

class LicensesPage extends StatelessWidget {
  const LicensesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium?.copyWith(height: 1.5);
    Widget item(String s) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('•  '),
            Expanded(child: Text(s, style: theme.textTheme.bodySmall?.copyWith(height: 1.45))),
          ]),
        );
    return _SubPage(title: L('Gizlilik ve lisanslar', 'Privacy and licenses'), children: [
      SectionLabel(L('Gizlilik', 'Privacy'), padding: const EdgeInsets.fromLTRB(4, 4, 4, 8)),
      Panel(children: [
        Text(
          L('Tüm kitapların, kelime listen ve ayarların yalnızca bu cihazda saklanır. API anahtarları da yalnızca cihazda tutulur ve sadece seçtiğin servise gönderilir. "Sözlüğe ekle ve bildir" ile eklediğin kelime ve Türkçesi (İngilizce tanımı ve uygulama sürümüyle) sözlüğü geliştirmek için bize gönderilir. "Anlam yanlış" dediğinde kelime, gösterilen Türkçe ve kelimenin geçtiği tek cümle de bize gönderilir. Kişisel bilgi, kitabın adı ve kitabın geri kalanı gönderilmez.',
              'All your books, your word list and your settings are stored only on this device. API keys are also kept only on the device and are sent only to the service you choose. A word and its Turkish that you add with "Add to dictionary and report" (with its English definition and the app version) are sent to us to improve the dictionary. When you tap "Wrong meaning", the word, the Turkish shown and the one sentence it is in are sent to us too. No personal data, no book title and nothing else from the book is sent.'),
          style: body,
        ),
        if (Ads.enabled) ...[
          const SizedBox(height: 10),
          Text(
            L('Uygulama ücretsizdir ve reklamlarla desteklenir. Reklamları Google AdMob gösterir; bunun için Google, cihazın reklam kimliği, IP adresi ve yaklaşık konum gibi bilgileri toplayıp kullanabilir. Avrupa Ekonomik Alanı, Birleşik Krallık ve İsviçre\'de kişiselleştirilmiş reklam için önce izin istenir; bu izni aşağıdan değiştirebilirsin. Kitap metinlerin, kelime listen ve sözlük aramaların reklam servisine gönderilmez. Ayrıntılar: policies.google.com/technologies/ads',
                'The app is free and supported by ads. Ads are shown by Google AdMob; for this Google may collect and use information such as the device\'s advertising ID, IP address and approximate location. In the European Economic Area, the UK and Switzerland you are asked for consent before personalised ads; you can change it below. Your book texts, word list and dictionary searches are not sent to the ad service. Details: policies.google.com/technologies/ads'),
            key: const ValueKey('privacy-ads'),
            style: body,
          ),
          ValueListenableBuilder(
            valueListenable: Ads.privacyOptionsRequired,
            builder: (context, required, _) => !required
                ? const SizedBox.shrink()
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton.icon(
                        key: const ValueKey('ad-privacy-options'),
                        icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                        label: Text(L('Reklam izinlerini değiştir', 'Change ad consent')),
                        onPressed: Ads.showPrivacyOptions,
                      ),
                    ),
                  ),
          ),
        ],
      ]),
      SectionLabel(L('Sözlük kaynakları', 'Dictionary sources')),
      Panel(children: [
        item(L('Kelime anlamları: İngilizce Vikisözlük\'teki Türkçe çeviriler, kaikki.org / wiktextract üzerinden (1 Ekim 2026 dökümü; CC BY-SA 4.0). Yazarlar: Vikisözlük katkıcıları',
            'Word meanings: Turkish translations in the English Wiktionary, via kaikki.org / wiktextract (dump of 1 October 2026; CC BY-SA 4.0). Authors: Wiktionary contributors')),
        item('Princeton WordNet 3.0 (WordNet License)'),
        item(L('KeNet Türkçe WordNet, Starlang / Özyeğin Üniversitesi (CC BY-SA 4.0)', 'KeNet Turkish WordNet, Starlang / Özyeğin University (CC BY-SA 4.0)')),
        item('Collaborative Interlingual Index (CC BY 4.0)'),
        item(L('Kalıplar: İngilizce ve Türkçe Vikisözlük, kaikki.org üzerinden (CC BY-SA 4.0)', 'Expressions: English and Turkish Wiktionary via kaikki.org (CC BY-SA 4.0)')),
        item(L('Çevirili örnek cümleler: Tatoeba katkıcıları, tatoeba.org (CC BY 2.0 FR; bazı cümleler CC0). Her cümlenin numarası ve yazarı cümlenin altında yazılıdır; cümle tatoeba.org/sentences/show/numara adresinde bulunur.',
            'Example sentences with translations: Tatoeba contributors, tatoeba.org (CC BY 2.0 FR; some sentences CC0). Each sentence shows its number and author below it; the sentence is at tatoeba.org/sentences/show/number.')),
        item(L('Ücretsiz kitaplar: Pratham Books / StoryWeaver hikâyeleri (CC BY 4.0, metin ve resimler, global-asp/pb-source ve pb-imagebank üzerinden); Project Gutenberg kamu malı kitaplar',
            'Free books: Pratham Books / StoryWeaver stories (CC BY 4.0, text and pictures, via global-asp/pb-source and pb-imagebank); public-domain books from Project Gutenberg')),
        item(L('Türkçe → İngilizce sözlük: İngilizce Vikisözlük\'teki Türkçe kelimeler, kaikki.org üzerinden (CC BY-SA 4.0); kelime sıklığı: FrequencyWords / OpenSubtitles 2018 (CC BY-SA 4.0); örnek cümleler: Tatoeba katkıcıları (CC BY 2.0 FR)',
            'Turkish → English dictionary: Turkish entries of the English Wiktionary via kaikki.org (CC BY-SA 4.0); word frequency: FrequencyWords / OpenSubtitles 2018 (CC BY-SA 4.0); example sentences: Tatoeba contributors (CC BY 2.0 FR)')),
        item(L('Türkçe ücretsiz kitaplar: Vikikaynak\'taki kamu malı eserler (tr.wikisource.org; yazarları 1955\'ten önce ölmüş eserler ve anonim halk anlatıları); A1–B1 öyküler bu uygulama için yazıldı. Kelimenin cümledeki anlamı Tatoeba cümle çiftlerinden çıkarılır.',
            'Turkish free books: public-domain works from Turkish Wikisource (tr.wikisource.org; authors who died before 1955 and anonymous folk tales); the A1–B1 stories were written for this app. The meaning of a word in its sentence is learned from Tatoeba sentence pairs.')),
        item(L('İsteğe bağlı çevrimdışı çeviri (Windows, ayrıca indirilir): OPUS-MT opus-mt-tc-big-en-tr, Helsinki-NLP / Tiedemann ve ark.; ONNX sürümü onnx-community (CC BY 4.0)',
            'Optional offline translation (Windows, downloaded separately): OPUS-MT opus-mt-tc-big-en-tr, Helsinki-NLP / Tiedemann et al.; ONNX version by onnx-community (CC BY 4.0)')),
        item(L('Kategori listeleri, kelime kökleri ve ekler bu uygulama için hazırlandı (CC BY-SA 4.0)', 'Category lists, word roots and affixes written for this app (CC BY-SA 4.0)')),
        item(L('Uygulamadaki sözlük veritabanı bu kaynaklardan uyarlanmıştır ve aynı lisansla (CC BY-SA 4.0) paylaşılır. Lisans metinleri: creativecommons.org/licenses/by-sa/4.0 · gnu.org/licenses/gpl-3.0',
            'The dictionary database in the app is adapted from these sources and shared under the same licence (CC BY-SA 4.0). Licence texts: creativecommons.org/licenses/by-sa/4.0 · gnu.org/licenses/gpl-3.0')),
      ]),
      SectionLabel(L('Yazı tipleri ve sesler', 'Fonts and voices')),
      Panel(children: [
        item(L('Yazı tipleri: Inter ve Literata (SIL Open Font License 1.1)', 'Fonts: Inter and Literata (SIL Open Font License 1.1)')),
        item(L('Sesler: Kokoro-82M (Apache 2.0), Piper John (LibriVox kayıtları kamu malı; model MIT), EMA Lightning Türkçe (Apache 2.0), ONNX Runtime (MIT), sherpa-onnx (Apache 2.0), eSpeak NG (GPL-3.0)', 'Voices: Kokoro-82M (Apache 2.0), Piper John (LibriVox recordings public domain; model MIT), EMA Lightning Turkish (Apache 2.0), ONNX Runtime (MIT), sherpa-onnx (Apache 2.0), eSpeak NG (GPL-3.0)')),
      ]),
      SectionLabel(L('Yazılım', 'Software')),
      Panel(children: [
        item(L('Storilex açık kaynaklıdır (GPL-3.0): github.com/hamitgk-beep/vocabloom', 'Storilex is open source (GPL-3.0): github.com/hamitgk-beep/vocabloom')),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.description_outlined, size: 18),
            label: Text(L('Kullanılan kütüphanelerin lisansları', 'Licences of the libraries used')),
            onPressed: () => showLicensePage(context: context, applicationName: 'Storilex'),
          ),
        ),
      ]),
    ]);
  }
}

/// The online translation / summary service: provider, key, model, test.
class AiServicePage extends StatefulWidget {
  final AppState app;
  const AiServicePage({super.key, required this.app});

  @override
  State<AiServicePage> createState() => _AiServicePageState();
}

class _AiServicePageState extends State<AiServicePage> {
  late String providerId = AiSettings.activeId(widget.app.user) ?? 'gemini';
  final key = TextEditingController();
  final model = TextEditingController();
  final url = TextEditingController();
  bool obscure = true;
  String? testResult;
  bool testing = false;

  @override
  void initState() {
    super.initState();
    if (!providerById.containsKey(providerId)) providerId = providers.first.id;
    _loadFields();
  }

  @override
  void dispose() {
    key.dispose();
    model.dispose();
    url.dispose();
    super.dispose();
  }

  void _loadFields() {
    final u = widget.app.user;
    final p = providerById[providerId]!;
    key.text = u.getSetting('ai_key_$providerId') ?? (providerId == 'anthropic' ? u.getSetting('api_key') ?? '' : '');
    model.text = u.getSetting('ai_model_$providerId') ?? p.defaultModel;
    url.text = u.getSetting('ai_url_$providerId') ?? p.baseUrl;
    testResult = null;
  }

  void _save() {
    final u = widget.app.user;
    u.setSetting('ai_provider', providerId);
    u.setSetting('ai_key_$providerId', key.text.trim().isEmpty ? null : key.text.trim());
    final m = model.text.trim();
    // The default is not saved, so a later version's better default applies.
    u.setSetting('ai_model_$providerId', m.isEmpty || m == providerById[providerId]!.defaultModel ? null : m);
    u.setSetting('ai_url_$providerId', url.text.trim().isEmpty ? null : url.text.trim());
  }

  Future<void> _test() async {
    _save();
    final svc = AiService.fromSettings(widget.app.user);
    if (svc == null) {
      setState(() => testResult = L('Eksik bilgi var (anahtar, model veya adres).', 'Some information is missing (key, model or address).'));
      return;
    }
    setState(() {
      testing = true;
      testResult = null;
    });
    try {
      final r = await svc.translateChunk(['The weather is lovely today.']);
      if (!mounted) return;
      setState(() => testResult = L('Çalışıyor ✓  "${r.translations.firstOrNull ?? ''}"', 'Working ✓  "${r.translations.firstOrNull ?? ''}"'));
      widget.app.analyzer.tick();
    } catch (e) {
      if (mounted) setState(() => testResult = L('Hata: ${errorText(e)}', 'Error: ${errorText(e)}'));
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final u = app.user;
    final theme = Theme.of(context);
    final p = providerById[providerId]!;
    final showUrl = p.kind == ApiKind.azure || p.id == 'custom' || p.id == 'ollama' || p.id == 'openrouter';
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4))),
          ]),
        );
    return _SubPage(title: L('Yapay zekâ servisi', 'AI service'), children: [
      Panel(children: [
        Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(gradient: Brand.gradient, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(L('Kendi anahtarınla yapay zekâ', 'AI with your own key'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ]),
        point(Icons.forum_rounded, L('Kelime, cümle, gramer ve sözlükteki "Yapay zekâya sor" düğmelerini çalıştırır.', 'Powers the "Ask the AI" buttons on words, sentences, grammar and the dictionary.')),
        point(Icons.translate_rounded, L('İnternet olunca kitaplarının cümle çevirilerini ve bölüm özetlerini hazırlayıp cihaza kaydeder.', 'When online, prepares sentence translations and chapter summaries of your books and saves them on the device.')),
        point(Icons.savings_rounded, L('Google Gemini\'nin ücretsiz planı yeterli. Ücret varsa kendi hesabından düşer.', 'Google Gemini\'s free plan is enough. Any fee is billed to your own account.')),
        point(Icons.lock_rounded, L('Anahtar yalnızca bu cihazda saklanır. Uygulamanın geri kalanı servis olmadan da çalışır.', 'The key stays on this device. The rest of the app works without the service.')),
      ]),
      SectionLabel(L('Servis', 'Service')),
      Panel(children: [
        DropdownButtonFormField<String>(
          initialValue: providerId,
          isExpanded: true,
          decoration: InputDecoration(labelText: L('Servis', 'Service')),
          items: [for (final x in providers) DropdownMenuItem(value: x.id, child: Text(x.name))],
          onChanged: (v) => setState(() {
            _save();
            providerId = v!;
            _loadFields();
            u.setSetting('ai_provider', providerId);
          }),
        ),
        if (keyGuides.containsKey(p.id))
          KeyGuideCard(providerId: p.id)
        else if (p.keyHelp.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(p.keyHelp, style: theme.textTheme.bodySmall)),
        const SizedBox(height: 12),
        if (showUrl) ...[
          TextField(
            controller: url,
            decoration: InputDecoration(
              labelText: p.kind == ApiKind.azure
                  ? L('Uç nokta (https://<kaynak>.openai.azure.com)', 'Endpoint (https://<resource>.openai.azure.com)')
                  : L('Adres (base URL)', 'Address (base URL)'),
            ),
            onChanged: (_) => _save(),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: key,
          obscureText: obscure,
          decoration: InputDecoration(
            labelText: p.needsKey ? L('API anahtarı', 'API key') : L('API anahtarı (gerekmiyorsa boş bırak)', 'API key (leave empty if not needed)'),
            suffixIcon: IconButton(icon: Icon(obscure ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => obscure = !obscure)),
          ),
          onChanged: (_) => _save(),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: model,
          decoration: InputDecoration(
            labelText: p.kind == ApiKind.azure ? L('Dağıtım (deployment) adı', 'Deployment name') : L('Model adı', 'Model name'),
            helperText: L('Servisin model listesinden istediğini yazabilirsin. Varsayılan: ${p.defaultModel}', 'You can enter any model from the service\'s list. Default: ${p.defaultModel}'),
            helperMaxLines: 2,
          ),
          onChanged: (_) => _save(),
        ),
        const SizedBox(height: 14),
        Row(children: [
          FilledButton.tonalIcon(
            onPressed: testing ? null : _test,
            icon: testing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.wifi_tethering),
            label: Text(L('Bağlantıyı dene', 'Test connection')),
          ),
        ]),
        if (testResult != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(testResult!)),
        if (!p.vision)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
                L('Not: ${p.name} resimdeki yazıyı okuyamaz; taranmış PDF için cihazın kendi OCR\'ı kullanılır.', 'Note: ${p.name} cannot read text in images; the device\'s own OCR is used for scanned PDFs.'),
                style: theme.textTheme.bodySmall),
          ),
      ]),
      SectionLabel(L('Tarama', 'Scanning')),
      Panel(padding: const EdgeInsets.fromLTRB(16, 4, 8, 4), children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(L('İnternet olunca kitapları otomatik tara', 'Scan books automatically when online')),
          subtitle: Text(L('Kitaplar çevrilir, sonra sözlükte yalnızca İngilizce açıklaması olan kalıplar Türkçeye çevrilip cihaza kaydedilir. Bağlı yapay zekâ servisini kullanır (ücretli olabilir), bu yüzden sen açana kadar kapalı. Kapalıysa kitap menüsünden elle başlatabilirsin.',
              'Books are translated first; then dictionary entries that only have an English definition are translated into Turkish and saved on the device. It uses your connected AI service (which may cost money), so it stays off until you turn it on. When off, you can start it from the book menu.')),
          value: app.analyzer.enabled,
          onChanged: (v) => setState(() {
            u.setSetting('auto_analyze', v ? '1' : '0');
            if (v) app.analyzer.tick();
          }),
        ),
        ValueListenableBuilder<String?>(
          valueListenable: app.analyzer.dictStatus,
          builder: (context, s, _) => s == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(s, style: theme.textTheme.bodySmall)),
        ),
      ]),
    ]);
  }
}
