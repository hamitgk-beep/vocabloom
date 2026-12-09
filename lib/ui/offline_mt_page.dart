import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ai/device_translate.dart';
import '../ai/local_ai.dart' show formatBytes;
import '../app_state.dart';
import '../l10n.dart';
import '../mt/offline_mt.dart';

const _offeredKey = 'offline_mt_offered';

/// The size, license and limits of the model, then Download or Cancel. With
/// [intro] (the first-run offer) a line first says what it is for.
Future<bool?> askOfflineMtDownload(BuildContext context, MtModelSpec spec, {String? intro}) => showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const ValueKey('offline-mt-consent'),
        title: Text(L('Çeviri modeli indirilsin mi?', 'Download the translation model?')),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (intro != null) ...[Text(intro), const SizedBox(height: 8)],
            Text(L('Boyut: ${formatBytes(spec.totalBytes)} (bir kez indirilir, cihazında kalır).',
                'Size: ${formatBytes(spec.totalBytes)} (downloaded once, stays on your device).')),
            if (!kIsWeb && Platform.isAndroid) ...[
              const SizedBox(height: 8),
              Text(L('Büyük bir dosyadır: Wi-Fi ile indirmen önerilir.', 'It is a large file: downloading over Wi-Fi is recommended.')),
            ],
            const SizedBox(height: 8),
            Text(L('Lisans: ${spec.license}. Kaynak: ${spec.attribution}.', 'License: ${spec.license}. Credit: ${spec.attribution}.')),
            const SizedBox(height: 8),
            Text(L('Ücretsizdir ve indirildikten sonra internet gerekmez. Hiçbir ücretli servis kullanılmaz.',
                'It is free and needs no internet once downloaded. No paid service is used.')),
            const SizedBox(height: 8),
            Text(L('Makine çevirisidir: deyimlerde ve çok anlamlı kelimelerde yanılabilir.', 'It is machine translation: it can be wrong with idioms and words with several meanings.'),
                style: TextStyle(color: Theme.of(c).hintColor)),
          ]),
        ),
        actions: [
          TextButton(key: const ValueKey('offline-mt-consent-no'), onPressed: () => Navigator.pop(c, false), child: Text(L('Vazgeç', 'Cancel'))),
          FilledButton(key: const ValueKey('offline-mt-consent-yes'), onPressed: () => Navigator.pop(c, true), child: Text(L('İndir', 'Download'))),
        ],
      ),
    );

/// Whether the first-run offer is due: on Windows (phones translate with
/// the phone's own model), once, when the model is not there and the
/// learner has not turned the feature on or off before.
bool offlineMtOfferDue(AppState app, OfflineMt mt) =>
    OfflineMt.platformSupported &&
    !DeviceTranslate.supported &&
    !mt.installed &&
    mt.state.status != OfflineMtStatus.downloading &&
    app.user.getSetting(_offeredKey) == null &&
    app.user.getSetting('offline_mt') == null;

/// Offers the model once, so sentences in the word and sentence panels get
/// their Turkish without a tap. Declining is remembered; Settings > Offline
/// translation still has the download. The download runs in the background.
Future<void> offerOfflineMt(BuildContext context, AppState app, {OfflineMt? mt, MtFetch? fetch}) async {
  mt ??= OfflineMt.instance;
  if (!offlineMtOfferDue(app, mt)) return;
  app.user.setSetting(_offeredKey, '1');
  final ok = await askOfflineMtDownload(
    context,
    mt.spec,
    intro: L('Kitaptaki cümlelerin Türkçesi, kelime ve cümle panellerinde otomatik görünsün mü? Bunun için ücretsiz çeviri modeli bir kez indirilir. İstersen sonra Ayarlar > Çevrimdışı çeviri bölümünden de indirebilirsin.',
        'Show the Turkish of book sentences automatically in the word and sentence panels? A free translation model is downloaded once for this. You can also download it later in Settings > Offline translation.'),
  );
  if (ok != true) return;
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      key: const ValueKey('offline-mt-offer-started'),
      content: Text(L('Çeviri modeli indiriliyor. İlerlemeyi Ayarlar > Çevrimdışı çeviri bölümünde görebilirsin.',
          'The translation model is downloading. You can follow it in Settings > Offline translation.')),
    ));
  }
  if (await mt.download(fetch: fetch)) mt.setEnabled(app.user, true);
}

/// Settings > Offline translation (Windows, Android): the learner chooses to download
/// the OPUS-MT model after seeing its size and license, can cancel the
/// download, turn the feature off and delete the model.
class OfflineMtPage extends StatelessWidget {
  final AppState app;
  final OfflineMt mt;
  OfflineMtPage({super.key, required this.app, OfflineMt? mt}) : mt = mt ?? OfflineMt.instance;

  MtModelSpec get _spec => mt.spec;

  Future<void> _askDownload(BuildContext context) async {
    if (await askOfflineMtDownload(context, _spec) != true) return;
    if (await mt.download()) mt.setEnabled(app.user, true);
  }

  Future<void> _askRemove(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L('Model silinsin mi?', 'Delete the model?')),
        content: Text(L('${formatBytes(_spec.totalBytes)} yer açılır. Daha önce çevrilen cümleler saklanır; kitapların ve kelimelerin etkilenmez.',
            'Frees ${formatBytes(_spec.totalBytes)}. Sentences translated before are kept; your books and words are not affected.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(L('Vazgeç', 'Cancel'))),
          FilledButton(key: const ValueKey('offline-mt-remove-yes'), onPressed: () => Navigator.pop(c, true), child: Text(L('Sil', 'Delete'))),
        ],
      ),
    );
    if (ok == true) await mt.remove(app.user);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(L('Çevrimdışı çeviri', 'Offline translation'))),
      body: ListenableBuilder(
        listenable: mt,
        builder: (context, _) {
          final s = mt.state;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(
              L('Cümle panelinde Türkçe çeviriyi internetsiz ve ücretsiz gösterir. ${Platform.isAndroid ? 'Telefonun hazır çevirisinden (Google ML Kit) daha doğrudur, ama bir cümlenin çevrilmesi birkaç saniye sürebilir. ' : ''}Sen indirmeden hiçbir şey indirilmez.\n\nÇeviriler bir yazılım tarafından otomatik üretilir ve hata içerebilir; özellikle deyimlerde ve birden çok anlamı olan kelimelerde. Yalnızca cümlenin Türkçesini göstermek için kullanılır: sözlük anlamlarını, deyimleri ve tekrar kartlarının puanlamasını değiştirmez.',
                  'Shows the Turkish of a sentence without internet, for free. ${Platform.isAndroid ? "More accurate than the phone's built-in translation (Google ML Kit), but a sentence can take a few seconds. " : ''}Nothing is downloaded until you choose to.\n\nThe translations are made automatically by software and may contain mistakes, especially with idioms and words that have several meanings. They are only used to show a sentence in Turkish: they never change dictionary meanings, idioms or how review cards are scored.'),
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(L('OPUS-MT · İngilizce → Türkçe', 'OPUS-MT · English → Turkish'), style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(L('Boyut: ${formatBytes(_spec.totalBytes)}', 'Size: ${formatBytes(_spec.totalBytes)}'), key: const ValueKey('offline-mt-size')),
                  Text(L('Lisans: ${_spec.license}', 'License: ${_spec.license}'), key: const ValueKey('offline-mt-license')),
                  Text(_spec.attribution, style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => launchUrl(Uri.parse(_spec.pageUrl), mode: LaunchMode.externalApplication),
                      child: Text(L('Model sayfası ve lisans', 'Model page and license')),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            ...switch (s.status) {
              OfflineMtStatus.downloading => [
                  LinearProgressIndicator(key: const ValueKey('offline-mt-progress'), value: s.fraction),
                  const SizedBox(height: 8),
                  Text('${formatBytes(s.received)} / ${formatBytes(s.total)}'),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const ValueKey('offline-mt-cancel'),
                      onPressed: mt.cancel,
                      icon: const Icon(Icons.close_rounded),
                      label: Text(L('İndirmeyi iptal et', 'Cancel the download')),
                    ),
                  ),
                ],
              OfflineMtStatus.ready => [
                  SwitchListTile(
                    key: const ValueKey('offline-mt-enabled'),
                    contentPadding: EdgeInsets.zero,
                    value: mt.enabled(app.user),
                    onChanged: (v) => mt.setEnabled(app.user, v),
                    title: Text(L('Cümle çevirilerinde kullan', 'Use for sentence translations')),
                    subtitle: Text(L('Kapalıyken model diskte kalır ama kullanılmaz.', 'When off the model stays on disk but is not used.')),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('offline-mt-remove'),
                      onPressed: () => _askRemove(context),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(L('Modeli sil', 'Delete the model')),
                    ),
                  ),
                ],
              OfflineMtStatus.notInstalled || OfflineMtStatus.failed => [
                  if (s.error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(s.error!, key: const ValueKey('offline-mt-error'), style: TextStyle(color: theme.colorScheme.error)),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      key: const ValueKey('offline-mt-download'),
                      onPressed: () => _askDownload(context),
                      icon: const Icon(Icons.download_rounded),
                      label: Text(s.status == OfflineMtStatus.failed
                          ? L('Tekrar dene', 'Try again')
                          : L('Modeli indir (${formatBytes(_spec.totalBytes)})', 'Download the model (${formatBytes(_spec.totalBytes)})')),
                    ),
                  ),
                ],
            },
          ]);
        },
      ),
    );
  }
}
