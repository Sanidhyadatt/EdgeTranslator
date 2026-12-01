import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:edge_translator/core/constants/app_constants.dart';
import 'package:edge_translator/core/l10n/app_strings.dart';
import 'package:edge_translator/core/services/history_storage_service.dart';
import 'package:edge_translator/features/translation/data/datasources/sherpa_asr_service_impl.dart';
import 'package:edge_translator/features/translation/domain/models/chat_message.dart';
import 'package:edge_translator/features/translation/domain/services/nmt_service.dart';
import 'package:edge_translator/features/translation/presentation/widgets/history_view.dart';
import 'package:edge_translator/features/translation/presentation/widgets/pure_console_view.dart';
import 'package:edge_translator/features/translation/presentation/widgets/top_ad_banner.dart';
import 'package:edge_translator/features/translation/presentation/widgets/zen_header.dart';
import 'package:edge_translator/providers/service_providers.dart';
import 'package:edge_translator/providers/translation_pipeline_provider.dart';

class _StubNmtService implements NmtService {
  @override
  Future<void> initialize() async {}

  @override
  Future<String> translate(
    String text, {
    required String sourceLang,
    required String targetLang,
  }) async {
    return sourceLang == 'en' ? 'こんにちは' : 'Hello';
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  test('HistoryStorageService persists and reloads conversations across container restarts', () async {
    final tempDir = await Directory.systemTemp.createTemp('ikho_history_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final storage1 = HistoryStorageService(
      directoryResolver: () async => tempDir,
      enabled: true,
    );

    final container1 = ProviderContainer(
      overrides: [
        historyStorageServiceProvider.overrideWithValue(storage1),
        nmtServiceProvider.overrideWithValue(_StubNmtService()),
      ],
    );
    addTearDown(container1.dispose);

    final notifier1 = container1.read(translationPipelineProvider.notifier);
    await notifier1.processText('Hello', explicitSourceLang: TranslationLanguage.english);
    await storage1.flush();

    final storage2 = HistoryStorageService(
      directoryResolver: () async => tempDir,
      enabled: true,
    );
    final container2 = ProviderContainer(
      overrides: [
        historyStorageServiceProvider.overrideWithValue(storage2),
        nmtServiceProvider.overrideWithValue(_StubNmtService()),
      ],
    );
    addTearDown(container2.dispose);

    final notifier2 = container2.read(translationPipelineProvider.notifier);
    await notifier2.reloadHistory();

    final restored = container2.read(translationPipelineProvider).messages;
    expect(restored.length, 1);
    expect(restored.first.originalText, 'Hello');
    expect(restored.first.translatedText, 'こんにちは');
    expect(restored.first.sourceLang, TranslationLanguage.english);
    expect(restored.first.targetLang, TranslationLanguage.japanese);

    // Pending placeholder items should not be saved
    await storage1.saveMessages([
      ...restored,
      ChatMessage(
        id: 'pending-1',
        sourceLang: TranslationLanguage.english,
        targetLang: TranslationLanguage.japanese,
        originalText: 'Unfinished',
        translatedText: 'Translating...',
        timestamp: DateTime.now(),
      ),
    ]);
    final reloadedAfterPending = await storage1.loadMessages();
    expect(reloadedAfterPending.length, 1);

    notifier2.clearHistory();
    await storage2.flush();
    expect(await storage1.loadMessages(), isEmpty);
  });

  testWidgets('HistoryView groups conversations datewise in newest-first order (EN & JA)', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime.now();
    final todayMsg = ChatMessage(
      id: 'today-1',
      sourceLang: TranslationLanguage.english,
      targetLang: TranslationLanguage.japanese,
      originalText: 'Good morning',
      translatedText: 'おはようございます',
      timestamp: DateTime(now.year, now.month, now.day, 10, 15),
    );
    final yesterdayDt = DateTime(now.year, now.month, now.day - 1, 18, 40);
    final yesterdayMsg = ChatMessage(
      id: 'yesterday-1',
      sourceLang: TranslationLanguage.japanese,
      targetLang: TranslationLanguage.english,
      originalText: 'ありがとう',
      translatedText: 'Thank you',
      timestamp: yesterdayDt,
    );
    final olderDt = DateTime(2025, 11, 20, 9, 5);
    final olderMsg = ChatMessage(
      id: 'older-1',
      sourceLang: TranslationLanguage.english,
      targetLang: TranslationLanguage.japanese,
      originalText: 'Where is the exit?',
      translatedText: '出口はどこですか？',
      timestamp: olderDt,
    );

    final messages = [olderMsg, yesterdayMsg, todayMsg];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryView(
            strings: AppStrings.of(TranslationLanguage.english),
            messages: messages,
            onOpenInTranslate: (_) {},
            onPlayTranslation: (_) {},
            onOpenFullscreen: (_) {},
            onClearAll: () {},
          ),
        ),
      ),
    );

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Nov 20, 2025'), findsOneWidget);

    final todayY = tester.getTopLeft(find.text('Today')).dy;
    final yesterdayY = tester.getTopLeft(find.text('Yesterday')).dy;
    final olderY = tester.getTopLeft(find.text('Nov 20, 2025')).dy;
    expect(todayY, lessThan(yesterdayY));
    expect(yesterdayY, lessThan(olderY));

    // Verify Japanese localization of datewise headers
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HistoryView(
            strings: AppStrings.of(TranslationLanguage.japanese),
            messages: messages,
            onOpenInTranslate: (_) {},
            onPlayTranslation: (_) {},
            onOpenFullscreen: (_) {},
            onClearAll: () {},
          ),
        ),
      ),
    );

    expect(find.text('今日'), findsOneWidget);
    expect(find.text('昨日'), findsOneWidget);
    expect(find.text('2025年11月20日'), findsOneWidget);
  });

  testWidgets('TopAdBanner reserves fixed 52px slot below ZenHeader without overflow on 390x844', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    expect(AppConstants.admobAppId, 'ca-app-pub-2773632894504654~5802053529');
    expect(AppConstants.admobBannerUnitId, 'ca-app-pub-2773632894504654/4448288453');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ZenHeader(
                strings: AppStrings.of(TranslationLanguage.english),
                showDirectionPill: false,
                activeLanguage: TranslationLanguage.english,
              ),
              const TopAdBanner(reserveSlotOverride: true),
              const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );

    final headerRect = tester.getRect(find.byType(ZenHeader));
    final bannerRect = tester.getRect(find.byType(TopAdBanner));
    expect(bannerRect.height, 52.0);
    expect(bannerRect.top, closeTo(headerRect.bottom, 0.01));
  });

  testWidgets('Floating mic overlaps bottom-right of scroll area with no dead gap above text bar', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PureConsoleView(
            strings: AppStrings.of(TranslationLanguage.english),
            activeLanguage: TranslationLanguage.english,
            onLanguageChanged: (_) {},
            messages: const [],
            selectedMessage: null,
            onSelectMessage: (_) {},
            isBusy: false,
            isSlowMode: false,
            onDismissError: () {},
            onSendText: (_) {},
            onStartMic: () {},
            onPlayTranslation: (_) {},
            onPlayOriginal: (_) {},
            onOpenFullscreen: (_) {},
            onToggleSlowMode: () {},
          ),
        ),
      ),
    );

    final scrollRect = tester.getRect(find.byType(SingleChildScrollView));
    final micRect = tester.getRect(find.byIcon(Icons.mic_rounded));
    final textBarRect = tester.getRect(find.byType(TextField));

    // Mic floats inside the bottom-right of the scroll viewport (no dead horizontal gap)
    expect(micRect.bottom, lessThanOrEqualTo(scrollRect.bottom));
    expect(micRect.top, greaterThan(scrollRect.top));
    expect(micRect.center.dx, greaterThan(textBarRect.center.dx));
    expect(textBarRect.top - scrollRect.bottom, lessThan(24.0));
  });

  test('ASR pause splitting and English/Japanese punctuation formatting', () {
    // Two 0.5s speech segments separated by a 0.6s silence pause at 16 kHz
    final samples = Float32List(16000 * 2);
    for (var i = 1600; i < 9600; i++) {
      samples[i] = 0.2;
    }
    for (var i = 19200; i < 27200; i++) {
      samples[i] = 0.2;
    }
    final chunks = splitSpeechBySilencePauses(samples);
    expect(chunks.length, 2);

    // English punctuation
    expect(
      punctuateTranscriptSegment('do you know how we can get to the station.', language: 'en'),
      'Do you know how we can get to the station?',
    );
    expect(
      punctuateTranscriptSegment('how do I get to station', language: 'en'),
      'How do I get to station?',
    );
    expect(
      punctuateTranscriptSegment('hello', language: 'en'),
      'Hello.',
    );

    // Japanese punctuation
    expect(
      punctuateTranscriptSegment('どうやって駅まで行きますか', language: 'ja'),
      'どうやって駅まで行きますか？',
    );
    expect(
      punctuateTranscriptSegment('試験で成績を改善できます。', language: 'ja'),
      '試験で成績を改善できます。',
    );
    expect(
      punctuateTranscriptSegment('東京駅に着きました', language: 'ja'),
      '東京駅に着きました。',
    );
  });
}
