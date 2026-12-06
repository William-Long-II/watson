// Prints the Apple team that signed an app, as the updater reads it,
// and fails when there is none. The release build runs it on the app
// it has just signed, so that an update the updater would refuse is
// never published:
//
//     dart run tool/mac_team.dart build/macos/Build/Products/Release/watson.app
import 'dart:io';

import 'package:watson/platform/macos/mac_signature.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.length != 1) {
    stderr.writeln('usage: dart run tool/mac_team.dart <app>');
    exit(64);
  }
  final team = await macTeamOf(arguments.single);
  if (team == null) {
    stderr.writeln('${arguments.single} is not signed by a team');
    exit(1);
  }
  stdout.writeln(team);
}
