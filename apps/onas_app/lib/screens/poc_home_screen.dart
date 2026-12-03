import 'package:flutter/material.dart';

import '../controllers/tts_controller.dart';
import '../services/speech_service.dart';

class PocHomeScreen extends StatefulWidget {
  const PocHomeScreen({super.key, required this.controller});

  final TtsController controller;

  @override
  State<PocHomeScreen> createState() => _PocHomeScreenState();
}

class _PocHomeScreenState extends State<PocHomeScreen> {
  late final TextEditingController _assetRootCtrl;
  late final TextEditingController _textCtrl;

  @override
  void initState() {
    super.initState();
    _assetRootCtrl = TextEditingController();
    _textCtrl = TextEditingController(text: 'Hành lý.');
    widget.controller.addListener(_syncAssetRoot);
    widget.controller.bootstrap().then((_) {
      if (mounted && _assetRootCtrl.text.isEmpty) {
        _assetRootCtrl.text = widget.controller.assetRoot;
      }
    });
  }

  void _syncAssetRoot() {
    if (_assetRootCtrl.text.isEmpty && widget.controller.assetRoot.isNotEmpty) {
      _assetRootCtrl.text = widget.controller.assetRoot;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncAssetRoot);
    _assetRootCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final status = ctrl.engineStatus;
        final metrics = ctrl.metrics;

        return Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 680;
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 920),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Header(phase: status.phase),
                          const SizedBox(height: 16),
                          _AssetsCard(
                            assetRootCtrl: _assetRootCtrl,
                            controller: ctrl,
                            isWide: isWide,
                          ),
                          const SizedBox(height: 16),
                          _SynthesisCard(
                            textCtrl: _textCtrl,
                            controller: ctrl,
                          ),
                          const SizedBox(height: 16),
                          _MetricsCard(
                            metrics: metrics,
                            phonemesPreview: ctrl.phonemesPreview,
                            logs: ctrl.logs,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.phase});

  final EnginePhase phase;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (phase) {
      EnginePhase.ready => ('READY', Colors.green),
      EnginePhase.speaking => ('SPEAKING', Colors.blue),
      EnginePhase.initializing => ('INITIALIZING', Colors.blue),
      EnginePhase.stopping => ('STOPPING', Colors.orange),
      EnginePhase.error => ('ERROR', Colors.red),
      EnginePhase.uninitialized => ('UNINITIALIZED', Colors.grey),
    };

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Onas Audio — VieNeu-TTS v3 Turbo',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'Flutter Native Assets + onas-core (Rust) + audio.cpp Q8_0 · Giọng Ngọc Huyền (PR #234)',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        Chip(
          label: Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
          side: BorderSide(color: color.withValues(alpha: 0.5)),
        ),
      ],
    );
  }
}

class _AssetsCard extends StatelessWidget {
  const _AssetsCard({
    required this.assetRootCtrl,
    required this.controller,
    required this.isWide,
  });

  final TextEditingController assetRootCtrl;
  final TtsController controller;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final status = controller.engineStatus;
    final items = controller.assetStatus?.items ?? const <AssetFileStatus>[];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '1. LOCAL ASSETS & ENGINE',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: isWide ? 420 : double.infinity,
                  child: TextField(
                    key: const Key('assetRootField'),
                    controller: assetRootCtrl,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                      hintText: 'Path to assets/vieneu',
                    ),
                  ),
                ),
                OutlinedButton(
                  key: const Key('verifyAssetsBtn'),
                  onPressed: controller.isBusy
                      ? null
                      : () => controller.verifyAssets(assetRootCtrl.text),
                  child: const Text('Verify Assets'),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Threads: '),
                    DropdownButton<int>(
                      key: const Key('threadsDropdown'),
                      value: controller.threads,
                      items: const [1, 2, 4, 6, 8]
                          .map(
                            (v) => DropdownMenuItem<int>(
                              value: v,
                              child: Text('$v'),
                            ),
                          )
                          .toList(),
                      onChanged: controller.isBusy
                          ? null
                          : (val) {
                              if (val != null) controller.setThreads(val);
                            },
                    ),
                  ],
                ),
                FilledButton(
                  key: const Key('initEngineBtn'),
                  onPressed: controller.canInitialize
                      ? () => controller.initializeEngine(assetRootCtrl.text)
                      : null,
                  child: const Text('Initialize Engine'),
                ),
              ],
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: items
                    .map(
                      (item) => Container(
                        width: isWide ? 420 : double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).dividerColor,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                item.label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Text(
                              '${item.ok ? "OK" : "MISSING"} · ${item.detail}',
                              style: TextStyle(
                                fontSize: 12,
                                color: item.ok ? Colors.green : Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              status.audioDevice != null
                  ? 'Audio output: ${status.audioDevice} (${status.audioSampleRate} Hz, ${status.audioChannels} ch) · audio.cpp ${status.buildVersion}'
                  : 'Audio output: not opened',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _SynthesisCard extends StatelessWidget {
  const _SynthesisCard({
    required this.textCtrl,
    required this.controller,
  });

  final TextEditingController textCtrl;
  final TtsController controller;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '2. SYNTHESIS & PR #234 PRESETS',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kDefaultPresets
                  .map(
                    (preset) => ActionChip(
                      label: Text(preset.label),
                      onPressed: () {
                        textCtrl.text = preset.text;
                      },
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('textInputField'),
              controller: textCtrl,
              maxLines: 4,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Nhập văn bản tiếng Việt / English...',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton(
                  key: const Key('speakBtn'),
                  onPressed: controller.canSpeak
                      ? () => controller.speak(textCtrl.text)
                      : null,
                  child: const Text('Speak'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const Key('stopBtn'),
                  onPressed: controller.canStop ? controller.stop : null,
                  child: const Text('Stop'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricsCard extends StatelessWidget {
  const _MetricsCard({
    required this.metrics,
    required this.phonemesPreview,
    required this.logs,
  });

  final StreamingMetricsEvent? metrics;
  final String phonemesPreview;
  final List<String> logs;

  @override
  Widget build(BuildContext context) {
    final ttfa = metrics?.ttfaMs != null
        ? '${metrics!.ttfaMs!.toStringAsFixed(0)} ms'
        : '—';
    final frames = '${metrics?.frames ?? 0}';
    final dur = '${(metrics?.audioDurationS ?? 0).toStringAsFixed(2)} s';
    final elapsed = '${(metrics?.elapsedS ?? 0).toStringAsFixed(2)} s';
    final rtf = metrics?.rtf != null ? metrics!.rtf!.toStringAsFixed(3) : '—';
    final underruns = '${metrics?.underruns ?? 0}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '3. LIVE STREAMING METRICS',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _MetricTile(label: 'TTFA', value: ttfa),
                _MetricTile(label: 'FRAMES (80MS)', value: frames),
                _MetricTile(label: 'AUDIO DURATION', value: dur),
                _MetricTile(label: 'ELAPSED', value: elapsed),
                _MetricTile(label: 'RTF', value: rtf),
                _MetricTile(label: 'UNDERRUNS', value: underruns),
              ],
            ),
            const SizedBox(height: 12),
            SelectableText(
              'SEA-G2P phonemes: $phonemesPreview',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            const SizedBox(height: 8),
            Container(
              height: 130,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(6),
              ),
              child: ListView.builder(
                itemCount: logs.length,
                itemBuilder: (context, idx) => Text(
                  logs[idx],
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 132,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
