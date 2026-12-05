import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<void> showAiExportDialog(BuildContext context, {String? input}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _AiExportDialog(input: input),
  );
}

class _AiExportDialog extends StatefulWidget {
  const _AiExportDialog({this.input});

  final String? input;

  @override
  State<_AiExportDialog> createState() => _AiExportDialogState();
}

class _AiExportDialogState extends State<_AiExportDialog> {
  static const _scriptAsset = 'tools/enhance-video.mjs';
  final _filename = TextEditingController(text: 'enhanced.mp4');
  String? _input;
  String? _enhancer;
  String? _directory;
  Process? _process;
  bool _picking = false;
  bool _running = false;
  bool _cancelling = false;
  bool _reduceNoise = false;
  String _status = '';

  bool get _busy => _picking || _running;

  @override
  void initState() {
    super.initState();
    _input = widget.input;
    if (_input != null) _directory = File(_input!).parent.path;
  }

  @override
  void dispose() {
    _filename.dispose();
    if (_process case final process?) unawaited(_requestCancellation(process));
    super.dispose();
  }

  Future<String?> _pickFile(String title, List<String> extensions) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: title,
      type: FileType.custom,
      allowedExtensions: extensions,
    );
    final uri = files.firstOrNull?.uri;
    return uri != null && uri.isScheme('file') ? uri.toFilePath() : null;
  }

  Future<void> _choose(
    Future<String?> Function() pick,
    ValueSetter<String> select,
  ) async {
    setState(() => _picking = true);
    try {
      final path = await pick();
      if (mounted && path != null) {
        setState(() {
          select(path);
          _status = '';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _status = 'Could not open the file picker.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<String> _findNode() async {
    for (var directory in (Platform.environment['PATH'] ?? '').split(';')) {
      directory = directory.trim().replaceAll('"', '');
      if (!RegExp(r'^[A-Za-z]:[/\\]').hasMatch(directory)) continue;
      final executable = File.fromUri(
        Directory(directory).uri.resolve('node.exe'),
      );
      if (await executable.exists()) return executable.path;
    }
    throw StateError('Install Node.js 22 and reopen VidLooma.');
  }

  Future<void> _export() async {
    final filename = _filename.text.trim();
    if (RegExp(r'[<>:"/\\|?*]').hasMatch(filename) ||
        filename.length <= 4 ||
        !filename.toLowerCase().endsWith('.mp4')) {
      setState(() => _status = 'Enter a new MP4 filename.');
      return;
    }

    final output = File.fromUri(
      Directory(_directory!).uri
          .resolve(Uri(pathSegments: [filename]).toString()),
    ).path;
    setState(() {
      _running = true;
      _status = 'Preparing local export…';
    });
    Directory? workspace;
    File? script;
    try {
      final node = await _findNode();
      workspace = await Directory.systemTemp.createTemp('vidlooma-ai-tool-');
      script = File.fromUri(workspace.uri.resolve('enhance-video.mjs'));
      await script.writeAsString(await rootBundle.loadString(_scriptAsset));
      final process = await Process.start(
        node,
        [
          script.path,
          _input!,
          output,
          _enhancer!,
          if (_reduceNoise) '--reduce-noise',
        ],
        workingDirectory: workspace.path,
        environment: {'VIDLOOMA_ENHANCE_CANCEL': 'stdin'},
      );
      _process = process;
      if (_cancelling || !mounted) await _requestCancellation(process);
      final details = <String>[];
      final stdout = process.stdout.drain<void>();
      final stderr = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach((line) {
            if (<String>{
              'Extracting video frames…',
              'Extracting frames and reducing noise…',
              'Enhancing frames with Real-ESRGAN…',
              'Encoding MP4…',
            }.contains(line)) {
              if (mounted && !_cancelling) setState(() => _status = line);
            } else if (line.trim().isNotEmpty) {
              details.add(line.length > 200 ? line.substring(0, 200) : line);
              if (details.length > 4) details.removeAt(0);
            }
          });
      final code = await process.exitCode;
      await Future.wait([stdout, stderr]);
      if (!mounted) return;
      setState(() {
        if (code == 0) {
          _status = 'Saved to $output';
        } else if (_cancelling) {
          _status = 'Export canceled.';
        } else {
          _status = details.isEmpty
              ? 'Export failed. Check the required tools and try again.'
              : details.join('\n');
        }
      });
    } on StateError catch (error) {
      if (mounted) setState(() => _status = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Could not start the local export.');
      }
    } finally {
      _process = null;
      try {
        if (script != null && await script.exists()) await script.delete();
        if (workspace != null) await workspace.delete();
      } on FileSystemException {
        // A temporary script can be removed after the program exits.
      }
      if (mounted) {
        setState(() {
          _running = false;
          _cancelling = false;
        });
      }
    }
  }

  Future<void> _requestCancellation(Process process) async {
    try {
      process.stdin.writeln('cancel');
      await process.stdin.flush();
    } on Exception {
      // The child may already have finished.
    } on StateError {
      // The input stream closes when the child exits.
    }
  }

  Future<void> _cancel() async {
    setState(() {
      _cancelling = true;
      _status = 'Canceling export…';
    });
    if (_process case final process?) await _requestCancellation(process);
  }

  Widget _pathTile(String label, String? path, VoidCallback onTap) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(
        path ?? 'Choose…',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.folder_open_outlined),
      onTap: _busy ? null : onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('AI enhance & export'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Enhance a clip up to 15 seconds on this PC. '
                  'Requires Node.js 22, FFmpeg, and Real-ESRGAN with its models.',
                ),
                _pathTile(
                  'Source video',
                  _input,
                  () => _choose(
                    () => _pickFile('Choose a source clip', [
                      'mp4',
                      'mov',
                      'mkv',
                      'webm',
                      'avi',
                    ]),
                    (path) {
                      _input = path;
                      _directory ??= File(path).parent.path;
                    },
                  ),
                ),
                _pathTile(
                  'Real-ESRGAN executable',
                  _enhancer,
                  () => _choose(
                    () => _pickFile('Choose Real-ESRGAN', ['exe']),
                    (path) => _enhancer = path,
                  ),
                ),
                _pathTile(
                  'Output folder',
                  _directory,
                  () => _choose(
                    () async => (await FilePicker.pickDirectory(
                      dialogTitle: 'Choose an output folder',
                    ))?.toFilePath(),
                    (path) => _directory = path,
                  ),
                ),
                TextField(
                  controller: _filename,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Output filename',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Reduce noise before upscaling'),
                  subtitle: const Text('Light cleanup for grainy clips.'),
                  value: _reduceNoise,
                  onChanged: _busy
                      ? null
                      : (enabled) => setState(() => _reduceNoise = enabled),
                ),
                if (_running) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                ],
                if (_status.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: SelectableText(_status),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
          if (_running)
            TextButton(
              onPressed: _cancelling ? null : _cancel,
              child: const Text('Cancel export'),
            )
          else
            FilledButton(
              onPressed:
                  _busy ||
                      _input == null ||
                      _enhancer == null ||
                      _directory == null
                  ? null
                  : _export,
              child: const Text('Export MP4'),
            ),
        ],
      ),
    );
  }
}
