import 'package:flutter/material.dart';

import '../controllers/tts_controller.dart';
import '../services/speech_service.dart';
import '../theme/onas_theme.dart';

/// Standalone PoC/diagnostics screen wrapping [PocHomeBody] in a [Scaffold].
class PocHomeScreen extends StatelessWidget {
  const PocHomeScreen({super.key, required this.controller});

  final TtsController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: PocHomeBody(controller: controller),
            ),
          ),
        ),
      ),
    );
  }
}

/// Embeddable TTS engine diagnostics & synthesis preview section.
class PocHomeBody extends StatefulWidget {
  const PocHomeBody({super.key, required this.controller});

  final TtsController controller;

  @override
  State<PocHomeBody> createState() => _PocHomeBodyState();
}

class _PocHomeBodyState extends State<PocHomeBody> {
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

        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 680;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  phase: status.phase,
                  isRemoteMode: ctrl.isRemoteMode,
                  remoteConfigured: ctrl.remoteConfig.isConfigured,
                ),
                if (!ctrl.isRemoteMode) ...[
                  const SizedBox(height: 16),
                  _AssetsCard(
                    assetRootCtrl: _assetRootCtrl,
                    controller: ctrl,
                    isWide: isWide,
                  ),
                ],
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
            );
          },
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.phase,
    required this.isRemoteMode,
    required this.remoteConfigured,
  });

  final EnginePhase phase;
  final bool isRemoteMode;
  final bool remoteConfigured;

  @override
  Widget build(BuildContext context) {
    final palette = OnasThemeExtension.of(context);
    final (label, color, icon) = isRemoteMode
        ? (remoteConfigured
              ? ('ONLINE READY', palette.success, Icons.cloud_done_outlined)
              : ('UNCONFIGURED', palette.warning, Icons.cloud_off_outlined))
        : switch (phase) {
            EnginePhase.ready => ('READY', palette.success, Icons.check_circle_outline),
            EnginePhase.synthesizing => ('SYNTHESIZING', palette.info, Icons.graphic_eq),
            EnginePhase.initializing => ('INITIALIZING', palette.info, Icons.hourglass_top),
            EnginePhase.stopping => ('STOPPING', palette.warning, Icons.pause_circle_outline),
            EnginePhase.error => ('ERROR', palette.errorText, Icons.error_outline),
            EnginePhase.uninitialized => ('UNINITIALIZED', palette.primary, Icons.circle_outlined),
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
            Semantics(
              header: true,
              child: Text(
                isRemoteMode
                    ? 'Onas Audio — OpenAI Remote TTS'
                    : 'Onas Audio — VieNeu-TTS v3 Turbo',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              isRemoteMode
                  ? 'Streaming raw PCM qua SoLoud · Tiết kiệm RAM cho thiết bị yếu'
                  : 'Flutter Native Assets + onas-core (Rust) + audio.cpp Q8_0 · Giọng Ngọc Huyền (PR #234)',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: palette.primary,
              ),
            ),
          ],
        ),
        Semantics(
          container: true,
          liveRegion: true,
          label: 'Trạng thái engine: $label',
          child: ExcludeSemantics(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: color.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      softWrap: true,
                      style: TextStyle(color: color, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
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
    final palette = OnasThemeExtension.of(context);
    final status = controller.engineStatus;
    final items = controller.assetStatus?.items ?? const <AssetFileStatus>[];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                '1. LOCAL ASSETS & ENGINE',
                style: Theme.of(context).textTheme.labelLarge,
              ),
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
                      labelText: 'Asset root path',
                      hintText: 'Path to assets/vieneu',
                      constraints: BoxConstraints(minHeight: 48),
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
                    const ExcludeSemantics(child: Text('Threads: ')),
                    Semantics(
                      label: 'Threads',
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        child: Center(
                          widthFactor: 1,
                          child: Builder(
                            builder: (context) {
                              final maxCores =
                                  controller.deviceSpecs.logicalCores;
                              final threadOptions = List<int>.generate(
                                maxCores,
                                (i) => i + 1,
                              );
                              return DropdownButton<int>(
                                key: const Key('threadsDropdown'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                value: controller.threads.clamp(1, maxCores),
                                items: threadOptions
                                    .map(
                                      (v) => DropdownMenuItem<int>(
                                        value: v,
                                        child: Semantics(
                                          label: '$v luồng',
                                          child: ExcludeSemantics(
                                            child: Text('$v'),
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: controller.isBusy
                                    ? null
                                    : (val) {
                                        if (val != null) {
                                          controller.setThreads(val);
                                        }
                                      },
                              );
                            },
                          ),
                        ),
                      ),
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
                      (item) => MergeSemantics(
                        child: Container(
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
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '${item.ok ? "OK" : "MISSING"} · ${item.detail}',
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: item.ok
                                        ? palette.success
                                        : palette.errorText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              status.phase == EnginePhase.ready ||
                      status.phase == EnginePhase.synthesizing
                  ? 'TTS Engine: audio.cpp ${status.buildVersion} · threads: ${status.threads} · Playback: Flutter ${controller.audioPlayerEngine.label} (file-based)'
                  : 'TTS Engine: ${status.phase.name} · audio.cpp ${status.buildVersion} · Playback: Flutter ${controller.audioPlayerEngine.label} (file-based)',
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
            Semantics(
              header: true,
              child: Text(
                '2. SYNTHESIS & PR #234 PRESETS',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kDefaultPresets
                  .map(
                    (preset) => ActionChip(
                      label: Text(preset.label),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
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
                labelText: 'Text to synthesize',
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

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                '3. LIVE SYNTHESIS METRICS',
                style: Theme.of(context).textTheme.labelLarge,
              ),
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
              ],
            ),
            const SizedBox(height: 12),
            SelectableText(
              'SEA-G2P phonemes: $phonemesPreview',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            const SizedBox(height: 8),
            Semantics(
              container: true,
              label: 'Nhật ký tổng hợp',
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 100,
                  maxHeight: 240,
                ),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    border: Border.all(color: Theme.of(context).dividerColor),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: logs.length,
                    itemBuilder: (context, idx) => Text(
                      logs[idx],
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  ),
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
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 132),
        child: Container(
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
        ),
      ),
    );
  }
}
