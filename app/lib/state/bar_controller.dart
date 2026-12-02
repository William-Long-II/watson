import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/platform.dart';
import '../search/result.dart';
import 'icons.dart';
import 'providers.dart';

/// What the bar is showing.
class BarState {
  BarState({
    this.query = '',
    this.sections = const [],
    this.selected = 0,
    this.indexing = true,
    this.hotkey = Hotkey.altSpace,
    this.hotkeyTaken = false,
    this.lastShown,
    this.visible = false,
  }) : results = [for (final section in sections) ...section.results];

  final String query;
  final List<ResultSection> sections;

  /// Every row of [sections] in order, which is what the highlight and
  /// the arrow keys move through.
  final List<SearchResult> results;

  /// Index into [results] of the highlighted row.
  final int selected;

  /// True until the first scan of the sources finishes.
  final bool indexing;

  final Hotkey hotkey;

  /// True when another app holds [hotkey], so it cannot open the bar.
  final bool hotkeyTaken;

  /// The most recent time the bar came on screen.
  final BarShown? lastShown;

  /// False from the moment the bar starts closing until it is next shown.
  final bool visible;

  SearchResult? get selectedResult =>
      selected < results.length ? results[selected] : null;

  BarState copyWith({
    String? query,
    List<ResultSection>? sections,
    int? selected,
    bool? indexing,
    bool? hotkeyTaken,
    BarShown? lastShown,
    bool? visible,
  }) {
    return BarState(
      query: query ?? this.query,
      sections: sections ?? this.sections,
      selected: selected ?? this.selected,
      indexing: indexing ?? this.indexing,
      hotkey: hotkey,
      hotkeyTaken: hotkeyTaken ?? this.hotkeyTaken,
      lastShown: lastShown ?? this.lastShown,
      visible: visible ?? this.visible,
    );
  }
}

final barControllerProvider = NotifierProvider<BarController, BarState>(
  BarController.new,
);

class BarController extends Notifier<BarState> {
  bool _dismissing = false;

  @override
  BarState build() {
    final subscription = ref.watch(barWindowProvider).events.listen(_onEvent);
    ref.onDispose(subscription.cancel);
    return BarState();
  }

  /// Claims the hotkey and fills the sources. Call once, at launch.
  Future<void> start() async {
    final registered = await ref
        .read(barWindowProvider)
        .setHotkey(state.hotkey);
    state = state.copyWith(hotkeyTaken: !registered);

    final clock = Stopwatch()..start();
    await ref.read(searchEngineProvider).refresh();
    ref.read(timingsProvider).ms('indexed', clock.elapsedMicroseconds / 1000);
    state = state.copyWith(indexing: false);
    _search(state.query);
    unawaited(
      ref
          .read(iconsProvider.notifier)
          .load(ref.read(appsSourceProvider).iconPaths),
    );
  }

  void setQuery(String query) => _search(query);

  /// Moves the highlight by [delta] rows. With [wrap], stepping past
  /// either end comes round to the other; otherwise it stops there.
  void move(int delta, {bool wrap = false}) {
    final count = state.results.length;
    if (count == 0) return;
    final next = wrap
        ? (state.selected + delta) % count
        : (state.selected + delta).clamp(0, count - 1);
    state = state.copyWith(selected: next);
  }

  void select(int index) {
    if (index < 0 || index >= state.results.length) return;
    state = state.copyWith(selected: index);
  }

  /// Runs the highlighted result's action and closes the bar.
  Future<void> openSelected() async {
    final result = state.selectedResult;
    if (result == null) return;
    ref.read(usageStoreProvider).record(result.id);
    await dismiss();
    switch (result.action) {
      case OpenPath(:final path):
        ref.read(openerProvider).open(path);
    }
  }

  /// Clears the bar and hides it.
  Future<void> dismiss() async {
    // Opening an app also takes focus away, which would dismiss twice.
    if (_dismissing) return;
    _dismissing = true;
    try {
      state = state.copyWith(visible: false);
      _search('');
      await ref.read(barWindowProvider).hide();
    } finally {
      _dismissing = false;
    }
  }

  Future<void> quit() => ref.read(barWindowProvider).quit();

  void _onEvent(BarWindowEvent event) {
    switch (event) {
      case BarShown():
        state = state.copyWith(lastShown: event, visible: true);
      case BarBlurred():
        unawaited(dismiss());
    }
  }

  void _search(String query) {
    state = state.copyWith(
      query: query,
      sections: ref.read(searchEngineProvider).search(query),
      selected: 0,
    );
  }
}
