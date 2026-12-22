// Throwaway e2e for the Windows service host (connection manager) file paths.
// Runs the Flutter file transfer controller with TRANSFER_LIB against the host
// installed as a service on the same runner. One scenario per connection:
//   download: download [big, y, z]; y's first file is held open by another
//             process with no sharing, so the host cannot open it.
//   upload:   upload doc.txt into a host folder whose doc.txt is held open by
//             another process without delete sharing, so the final rename fails.
// When the jobs have ended, the test asks the driver for a screenshot of the
// host's connection manager window and waits for it before disconnecting.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class Session extends Fake implements FFI {
  @override
  final id = '127.0.0.1:21118';
  @override
  final sessionId = Uuid().v4obj();
  @override
  late final ffiModel = FfiModel(WeakReference(this));
}

Future<bool> waitUntil(bool Function() ready, Duration limit) async {
  final sw = Stopwatch()..start();
  while (sw.elapsed < limit) {
    if (ready()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return ready();
}

final build = Platform.environment['TRANSFER_BUILD'];
void result(String line) => print('RESULT $build $line');

int countFiles(String dir) => Directory(dir).existsSync()
    ? Directory(dir).listSync(recursive: true).whereType<File>().length
    : -1;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('repro cm', () async {
    final env = Platform.environment;
    final password = env['TRANSFER_PASSWORD']!;
    final root = env['REPRO_ROOT']!;
    final scenario = env['REPRO_SCENARIO']!;
    final shotReq = File(env['REPRO_SHOT_REQ']!);
    final shotDone = File(env['REPRO_SHOT_DONE']!);
    final sep = Platform.isWindows ? '\\' : '/';
    String j(List<String> parts) => parts.join(sep);
    platformFFI.setBindingForTesting(
        RustdeskImpl(DynamicLibrary.open(env['TRANSFER_LIB']!)));
    await bind.mainInit(appDir: '', customClientConfig: '');
    final session = Session();
    final model = FileModel(WeakReference(session));
    final jobs = model.jobController;
    final sid = session.sessionId;
    final connected = Completer<void>();
    final out = await Directory.systemTemp.createTemp('repro-out-');
    final jobErrors = <String>[];
    expect(
        bind.sessionAddSync(
            sessionId: sid,
            id: session.id,
            isFileTransfer: true,
            isViewCamera: false,
            isPortForward: false,
            isRdp: false,
            isTerminal: false,
            switchUuid: '',
            forceRelay: false,
            password: password,
            isSharedPassword: false,
            loginMethod: ''),
        isEmpty);
    final events =
        bind.sessionStart(sessionId: sid, id: session.id).listen((msg) {
      if (msg is! EventToUI_Event || msg.field0 == 'close') return;
      final e = jsonDecode(msg.field0) as Map<String, dynamic>;
      switch (e['name']) {
        case 'peer_info':
          session.ffiModel.pi.version = e['version'];
          session.ffiModel.pi.platform = e['platform'] ?? '';
          if (!connected.isCompleted) connected.complete();
          break;
        case 'file_dir':
          model.receiveFileDir(e);
          break;
        case 'empty_dirs':
          model.receiveEmptyDirs(e);
          break;
        case 'update_folder_files':
          jobs.updateFolderFiles(e);
          break;
        case 'job_error':
          jobErrors.add('${e["id"]}:${e["err"]}');
          model.handleJobError(e);
          break;
        case 'job_done':
          unawaited(jobs.jobDone(e));
          break;
        case 'msgbox':
          print('Peer status ${e["type"]} ${e["title"]} ${e["text"]}'
              .replaceAll(RegExp(r'[0-9]{6,}'), '...'));
          if (e['type'] == 'error' && !connected.isCompleted) {
            connected.completeError(StateError('${e["text"]}'));
          }
          if (e['type'] == 'input-password') {
            unawaited(bind.sessionLogin(
                sessionId: sid,
                osUsername: '',
                osPassword: '',
                password: password,
                remember: false));
          }
          break;
      }
    });
    final from = model.remoteController;
    final to = model.localController;
    from.options.value.isWindows = Platform.isWindows;
    to.options.value.isWindows = Platform.isWindows;
    from.options.value.showHidden = false;
    to.options.value.showHidden = false;

    bool finished(JobProgress job) =>
        job.state == JobState.done || job.state == JobState.error;
    String states(List<JobProgress> l) =>
        l.map((x) => '${x.id}=${x.state.name}').join(' ');
    String flat(String s) => s.replaceAll('\r', '').replaceAll('\n', ' / ');

    Future<void> screenshot() async {
      await Future<void>.delayed(const Duration(seconds: 3));
      shotReq.writeAsStringSync('$scenario');
      final ok = await waitUntil(
          () => shotDone.existsSync(), const Duration(seconds: 60));
      result('$scenario screenshot=$ok');
    }

    try {
      await connected.future.timeout(const Duration(seconds: 30));
      print('Connected to ${session.ffiModel.pi.platform} '
          '${session.ffiModel.pi.version} with ${env['TRANSFER_LIB']}');

      if (scenario == 'download') {
        final dest = j([out.path, 'download']);
        Directory(dest).createSync(recursive: true);
        expect(await from.openDirectory(root), isTrue);
        expect(await to.openDirectory(dest), isTrue);
        final before = jobs.jobTable.length;
        for (final n in ['big', 'y', 'z']) {
          from.selectedItems.add(
              from.directory.value.entries.singleWhere((f) => f.name == n));
        }
        await from.sendFiles(from.selectedItems, to.directoryData());
        from.selectedItems.clear();
        final newJobs = jobs.jobTable.sublist(before);
        final sw = Stopwatch()..start();
        final ok = await waitUntil(
            () => newJobs.every(finished), const Duration(seconds: 180));
        result('download all-finished=$ok after=${sw.elapsed.inSeconds}s '
            'jobs(big,y,z)=${states(newJobs)} '
            'big=${File(j([dest, 'big', 'blob.bin'])).existsSync()} '
            'y-files=${countFiles(j([dest, 'y']))} '
            'z-files=${countFiles(j([dest, 'z']))}/5 '
            'errors=${flat(jobErrors.join("|"))}');
        await screenshot();
      }

      if (scenario == 'upload') {
        final dest = env['REPRO_UPLOAD_DEST']!;
        expect(await to.openDirectory(j([root, 'up'])), isTrue);
        expect(await from.openDirectory(dest), isTrue);
        final before = jobs.jobTable.length;
        to.selectedItems.add(
            to.directory.value.entries.singleWhere((f) => f.name == 'doc.txt'));
        await to.sendFiles(to.selectedItems, from.directoryData());
        to.selectedItems.clear();
        final job = jobs.jobTable.sublist(before).single;
        final sw = Stopwatch()..start();
        final ok =
            await waitUntil(() => finished(job), const Duration(seconds: 60));
        result('upload finished=$ok after=${sw.elapsed.inSeconds}s '
            'state=${job.state.name} job.err=${flat(job.err)} '
            'errors=${flat(jobErrors.join("|"))}');
        await screenshot();
      }
    } finally {
      await bind
          .sessionClose(sessionId: sid)
          .timeout(const Duration(seconds: 8), onTimeout: () {});
      unawaited(events.cancel());
      session.ffiModel.dispose();
      await out.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
