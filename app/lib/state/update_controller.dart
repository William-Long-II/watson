import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/platform.dart';
import '../update/release.dart';
import '../version.dart';
import 'providers.dart';
import 'settings.dart';

/// Where looking for a newer Watson has got to.
sealed class UpdateState {
  const UpdateState();
}

/// Not looked yet.
final class UpdateUnknown extends UpdateState {
  const UpdateUnknown();
}

final class UpdateChecking extends UpdateState {
  const UpdateChecking();
}

/// This is the newest there is.
final class UpdateCurrent extends UpdateState {
  const UpdateCurrent();
}

final class UpdateAvailable extends UpdateState {
  const UpdateAvailable(this.release);
  final Release release;
}

/// Being fetched; [done] is from 0 to 1, or null while that is unknown.
final class UpdateDownloading extends UpdateState {
  const UpdateDownloading(this.release, [this.done]);
  final Release release;
  final double? done;
}

/// The installer has been started and Watson is about to close.
final class UpdateInstalling extends UpdateState {
  const UpdateInstalling(this.release);
  final Release release;
}

/// Looking, or installing [release], did not work.
final class UpdateFailed extends UpdateState {
  const UpdateFailed(this.message, {this.release});
  final String message;
  final Release? release;
}

final updateProvider = NotifierProvider<UpdateController, UpdateState>(
  UpdateController.new,
);

/// Looks for a newer release, and fetches and starts its installer
/// when asked to. Nothing is installed without the user saying so.
class UpdateController extends Notifier<UpdateState> {
  /// How long an answer stands before looking again unasked.
  static const _fresh = Duration(hours: 12);

  DateTime? _looked;

  @override
  UpdateState build() => const UpdateUnknown();

  /// Looks, if the user lets Watson look unasked and it has not looked
  /// lately. Says nothing when it cannot: nobody asked.
  Future<void> lookIfDue() async {
    if (!ref.read(settingsProvider).checkForUpdates) return;
    final now = ref.read(nowProvider)();
    final looked = _looked;
    if (looked != null && now.difference(looked) < _fresh) return;
    if (state case UpdateAvailable(:final release)) {
      // One waiting is still offered while a newer one is asked after.
      _looked = now;
      final newest = await _newest(release);
      if (ref.mounted && state is UpdateAvailable && newest != release) {
        state = UpdateAvailable(newest);
      }
      return;
    }
    if (state is! UpdateUnknown && state is! UpdateCurrent) return;
    await look(quiet: true);
  }

  /// What is published now if it is newer than [held], which may have
  /// been found hours ago; [held] when it is not, or nobody can say.
  Future<Release> _newest(Release held) async {
    try {
      final manifest = await ref.read(updateFeedProvider).manifest();
      if (!ref.mounted) return held;
      final release = releaseFrom(
        manifest,
        platform: ref.read(updatePlatformProvider),
      );
      return release != null && release.version > held.version ? release : held;
    } on Exception {
      return held;
    }
  }

  /// Looks now. With [quiet], a failure leaves things as they were.
  Future<void> look({bool quiet = false}) async {
    final before = state;
    if (before is UpdateChecking ||
        before is UpdateDownloading ||
        before is UpdateInstalling) {
      return;
    }
    _looked = ref.read(nowProvider)();
    state = const UpdateChecking();
    try {
      final manifest = await ref.read(updateFeedProvider).manifest();
      if (!ref.mounted) return;
      final release = releaseFrom(
        manifest,
        platform: ref.read(updatePlatformProvider),
      );
      if (release == null) {
        throw const UpdateFailure('The release is not described as expected.');
      }
      final mine = Version.parse(watsonVersion)!;
      state = release.version > mine
          ? UpdateAvailable(release)
          : const UpdateCurrent();
    } on UpdateFailure catch (failure) {
      if (!ref.mounted) return;
      state = quiet ? before : UpdateFailed(failure.message);
    } on Exception {
      // Whatever it was, not left looking for ever.
      if (!ref.mounted) return;
      state = quiet
          ? before
          : const UpdateFailed('Could not look for a newer version.');
    }
  }

  /// Fetches the release found, checks it is the file published, and
  /// starts its installer, which closes Watson and opens the new one.
  /// True when the installer was started.
  ///
  /// A copy that cannot replace itself opens the release's page
  /// instead, and stays open.
  Future<bool> install() async {
    final found = switch (state) {
      UpdateAvailable(:final release) => release,
      UpdateFailed(:final release?) => release,
      _ => null,
    };
    if (found == null) return false;
    final byHand = ref.read(updateByHandProvider);
    if (!byHand) state = UpdateDownloading(found);
    final release = await _newest(found);
    if (!ref.mounted) return false;
    if (byHand) {
      final opened = ref
          .read(openerProvider)
          .open(release.notes ?? releasePage);
      state = opened
          ? UpdateAvailable(release)
          : UpdateFailed('Its page could not be opened.', release: release);
      return false;
    }
    state = UpdateDownloading(release);
    try {
      final path = await ref
          .read(updateFeedProvider)
          .download(
            release,
            onProgress: (done) {
              if (ref.mounted && state is UpdateDownloading) {
                state = UpdateDownloading(release, done);
              }
            },
          );
      if (!ref.mounted) return false;
      await ref.read(updateInstallerProvider).install(path);
      if (!ref.mounted) return true;
      state = UpdateInstalling(release);
      return true;
    } on UpdateFailure catch (failure) {
      if (ref.mounted) state = UpdateFailed(failure.message, release: release);
      return false;
    } on Exception {
      // A full disk, a file held by another program: not left fetching
      // for ever, and the user may try again.
      if (ref.mounted) {
        state = UpdateFailed(
          'The update could not be fetched or started.',
          release: release,
        );
      }
      return false;
    }
  }
}
