import 'package:coora/core/models.dart';
import 'package:coora/features/files/files_keepalive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _LifecycleProbe extends StatefulWidget {
  const _LifecycleProbe({
    super.key,
    required this.slotKey,
    required this.inits,
    required this.disposes,
  });

  final String slotKey;
  final Map<String, int> inits;
  final Map<String, int> disposes;

  @override
  State<_LifecycleProbe> createState() => _LifecycleProbeState();
}

class _LifecycleProbeState extends State<_LifecycleProbe> {
  @override
  void initState() {
    super.initState();
    widget.inits[widget.slotKey] = (widget.inits[widget.slotKey] ?? 0) + 1;
  }

  @override
  void dispose() {
    widget.disposes[widget.slotKey] = (widget.disposes[widget.slotKey] ?? 0) + 1;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: Center(child: Text(widget.slotKey)),
  );
}

GoogleFile _file(
  String id, {
  String title = 'Doc',
  String embedUrl = 'https://docs.google.com/document/d/x/edit',
  String previewUrl = 'https://docs.google.com/document/d/x/preview',
}) => GoogleFile(
  id: id,
  title: title,
  type: 'doc',
  webViewUrl: 'https://docs.google.com/document/d/$id/edit',
  embedUrl: embedUrl.replaceAll('/x/', '/$id/'),
  previewUrl: previewUrl.replaceAll('/x/', '/$id/'),
);

void main() {
  test('activeFilesWorkspaceId matches workspace /files and legacy /file routes', () {
    expect(activeFilesWorkspaceId('/w/ws-1/files'), 'ws-1');
    expect(activeFilesWorkspaceId('/w/ws-1/files/'), 'ws-1');
    expect(activeFilesWorkspaceId('/w/ws-1/files?tab=1'), 'ws-1');
    expect(activeFilesWorkspaceId('/w/ws-1/file'), 'ws-1');
    expect(activeFilesWorkspaceId('/w/ws-1/chat'), isNull);
    expect(activeFilesWorkspaceId('/w/ws-1'), isNull);
    expect(activeFilesWorkspaceId('/'), isNull);
  });

  test('FileEmbedStore preserves insertion order and syncs or removes files', () {
    final store = FileEmbedStore();
    final a = _file('a', title: 'Alpha');
    final b = _file('b', title: 'Beta');
    final cNoEdit = _file('c', title: 'Preview Only', embedUrl: '');

    expect(store.open(a, preview: false), 'a:edit');
    expect(store.open(b, preview: false), 'b:edit');
    expect(store.open(a, preview: false), 'a:edit');
    expect(store.slots.map((s) => s.key).toList(), ['a:edit', 'b:edit']);

    expect(store.open(a, preview: true), 'a:preview');
    expect(
      store.slots.map((s) => s.key).toList(),
      ['a:edit', 'b:edit', 'a:preview'],
    );

    expect(store.open(cNoEdit, preview: false), 'c:preview');
    expect(store.open(cNoEdit, preview: true), 'c:preview');
    expect(
      store.slots.map((s) => s.key).toList(),
      ['a:edit', 'b:edit', 'a:preview', 'c:preview'],
    );

    final aUpdated = _file('a', title: 'Alpha Renamed');
    store.syncFiles([aUpdated, b]);
    expect(
      store.slots.map((s) => s.key).toList(),
      ['a:edit', 'b:edit', 'a:preview'],
    );
    expect(store.slots.first.file.title, 'Alpha Renamed');

    store.removeFile('a');
    expect(store.slots.map((s) => s.key).toList(), ['b:edit']);
  });

  test('KeepAliveWorkspaceStore keeps insertion order and evicts LRU', () {
    final store = KeepAliveWorkspaceStore(maxWorkspaces: 3);
    store.touch('w1');
    store.touch('w2');
    store.touch('w3');
    expect(store.ids, ['w1', 'w2', 'w3']);

    // Touching w1 refreshes recency without reordering existing stack slots.
    store.touch('w1');
    expect(store.ids, ['w1', 'w2', 'w3']);

    // Adding w4 evicts w2 (least recently used) and keeps remaining slot order.
    store.touch('w4');
    expect(store.ids, ['w1', 'w3', 'w4']);
  });

  testWidgets(
    'FileEmbedKeepAliveStack keeps iframes alive across file, mode, fullscreen, and tab switches',
    (tester) async {
      final store = FileEmbedStore();
      final a = _file('a', title: 'Alpha');
      final b = _file('b', title: 'Beta');
      final inits = <String, int>{};
      final disposes = <String, int>{};

      var activeKey = store.open(a, preview: false);
      var full = false;
      var tabOffstage = false;

      Widget buildHarness() => MaterialApp(
        home: Scaffold(
          body: Offstage(
            key: const ValueKey('keep-files-ws1'),
            offstage: tabOffstage,
            child: Column(
              children: [
                if (!full) const SizedBox(height: 40),
                Expanded(
                  key: const ValueKey('files-main'),
                  child: Row(
                    children: [
                      if (!full) const SizedBox(width: 100),
                      Expanded(
                        key: const ValueKey('files-viewer'),
                        child: Column(
                          children: [
                            Expanded(
                              key: const ValueKey('files-embed-area'),
                              child: FileEmbedKeepAliveStack(
                                slots: store.slots.toList(growable: false),
                                activeKey: activeKey,
                                itemBuilder: (_, slot) => _LifecycleProbe(
                                  key: ValueKey('probe-${slot.key}'),
                                  slotKey: slot.key,
                                  inits: inits,
                                  disposes: disposes,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildHarness());
      expect(inits['a:edit'], 1);
      expect(disposes['a:edit'], isNull);

      // File A -> File B -> File A must keep both mounted without dispose.
      activeKey = store.open(b, preview: false);
      await tester.pumpWidget(buildHarness());
      activeKey = store.open(a, preview: false);
      await tester.pumpWidget(buildHarness());
      expect(inits['a:edit'], 1);
      expect(inits['b:edit'], 1);
      expect(disposes['a:edit'], isNull);
      expect(disposes['b:edit'], isNull);

      // Edit -> Preview -> Edit keeps both slots alive.
      activeKey = store.open(a, preview: true);
      await tester.pumpWidget(buildHarness());
      activeKey = store.open(a, preview: false);
      await tester.pumpWidget(buildHarness());
      expect(inits['a:preview'], 1);
      expect(disposes['a:edit'], isNull);
      expect(disposes['a:preview'], isNull);

      // Fullscreen toggle preserves keyed ancestors & child states.
      full = true;
      await tester.pumpWidget(buildHarness());
      full = false;
      await tester.pumpWidget(buildHarness());
      expect(inits['a:edit'], 1);
      expect(disposes['a:edit'], isNull);

      // Workspace tab switch (offstage -> onstage) preserves states.
      tabOffstage = true;
      await tester.pumpWidget(buildHarness());
      tabOffstage = false;
      await tester.pumpWidget(buildHarness());
      expect(inits['a:edit'], 1);
      expect(disposes['a:edit'], isNull);

      // Unlinking B disposes B while A stays alive.
      store.removeFile('b');
      await tester.pumpWidget(buildHarness());
      expect(disposes['b:edit'], 1);
      expect(disposes['a:edit'], isNull);
    },
  );
}
