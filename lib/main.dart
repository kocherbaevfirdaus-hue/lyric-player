import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Song {
  Song(this.path);
  final String path;
  String get title => p.basenameWithoutExtension(path);
}

class PlayerController extends ChangeNotifier {
  PlayerController() {
    player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) next();
    });
    player.playerStateStream.listen((_) => notifyListeners());
  }

  static const _prefsKey = 'song_paths';

  final AudioPlayer player = AudioPlayer();
  final List<Song> songs = [];
  int? index;

  Song? get current =>
      (index != null && index! < songs.length) ? songs[index!] : null;

  Future<Directory> _musicDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'music'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final paths = prefs.getStringList(_prefsKey) ?? [];
    songs
      ..clear()
      ..addAll(paths.where((x) => File(x).existsSync()).map(Song.new));
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, songs.map((s) => s.path).toList());
  }

  Future<void> addFiles() async {
    final result = await FilePicker.platform
        .pickFiles(type: FileType.audio, allowMultiple: true);
    if (result == null) return;
    final dir = await _musicDir();
    for (final f in result.files) {
      final src = f.path;
      if (src == null) continue;
      final dest = p.join(dir.path, p.basename(src));
      if (!File(dest).existsSync()) await File(src).copy(dest);
      if (!songs.any((s) => s.path == dest)) songs.add(Song(dest));
    }
    await _save();
    notifyListeners();
  }

  Future<void> remove(int i) async {
    final song = songs[i];
    if (index == i) {
      await player.stop();
      index = null;
    } else if (index != null && i < index!) {
      index = index! - 1;
    }
    songs.removeAt(i);
    try {
      await File(song.path).delete();
    } catch (_) {}
    await _save();
    notifyListeners();
  }

  Future<void> playAt(int i) async {
    if (i < 0 || i >= songs.length) return;
    index = i;
    notifyListeners();
    try {
      await player.setFilePath(songs[i].path);
      player.play();
    } catch (_) {}
  }

  Future<void> next() async {
    if (songs.isEmpty) return;
    await playAt(((index ?? -1) + 1) % songs.length);
  }

  Future<void> previous() async {
    if (songs.isEmpty) return;
    if (player.position > const Duration(seconds: 3)) {
      await player.seek(Duration.zero);
      return;
    }
    await playAt(((index ?? 0) - 1 + songs.length) % songs.length);
  }

  Future<void> togglePlay() async {
    if (current == null) {
      if (songs.isNotEmpty) await playAt(0);
      return;
    }
    player.playing ? await player.pause() : player.play();
  }
}

final controller = PlayerController();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await controller.load();
  runApp(const MusicApp());
}

class MusicApp extends StatelessWidget {
  const MusicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Моя музыка',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.deepPurple,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const LibraryPage(),
    );
  }
}

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  void _openPlayer(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const PlayerPage()));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final songs = controller.songs;
        return Scaffold(
          appBar: AppBar(title: const Text('Моя музыка')),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: controller.addFiles,
            icon: const Icon(Icons.add),
            label: const Text('Добавить песни'),
          ),
          body: songs.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Пока пусто.\nНажми «Добавить песни» и выбери файлы.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 160),
                  itemCount: songs.length,
                  itemBuilder: (context, i) {
                    final selected = controller.index == i;
                    return ListTile(
                      leading: Icon(
                        selected ? Icons.graphic_eq : Icons.music_note,
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      title: Text(songs[i].title,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => controller.remove(i),
                      ),
                      onTap: () async {
                        await controller.playAt(i);
                        if (context.mounted) _openPlayer(context);
                      },
                    );
                  },
                ),
          bottomNavigationBar: controller.current == null
              ? null
              : _MiniPlayer(onTap: () => _openPlayer(context)),
        );
      },
    );
  }
}

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: SafeArea(
        child: ListTile(
          onTap: onTap,
          leading: const Icon(Icons.music_note),
          title: Text(controller.current!.title,
              maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: IconButton(
            icon: Icon(
                controller.player.playing ? Icons.pause : Icons.play_arrow),
            onPressed: controller.togglePlay,
          ),
        ),
      ),
    );
  }
}

class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сейчас играет')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final title = controller.current?.title ?? '';
            return OrientationBuilder(
              builder: (context, orientation) {
                const video = _VideoPlaceholder();
                final controls = _Controls(title: title);
                if (orientation == Orientation.landscape) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const Expanded(flex: 5, child: video),
                        const SizedBox(width: 24),
                        Expanded(flex: 4, child: controls),
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      video,
                      const SizedBox(height: 24),
                      Expanded(child: controls),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _VideoPlaceholder extends StatelessWidget {
  const _VideoPlaceholder();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              colors: [scheme.primaryContainer, scheme.tertiaryContainer],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.movie_creation_outlined, size: 48),
                SizedBox(height: 8),
                Text('Здесь будет видео'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final player = controller.player;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 16),
        const _SeekBar(),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.skip_previous),
              onPressed: controller.previous,
            ),
            const SizedBox(width: 12),
            StreamBuilder<PlayerState>(
              stream: player.playerStateStream,
              builder: (context, snapshot) {
                final playing = snapshot.data?.playing ?? false;
                return IconButton.filled(
                  iconSize: 48,
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  onPressed: controller.togglePlay,
                );
              },
            ),
            const SizedBox(width: 12),
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.skip_next),
              onPressed: controller.next,
            ),
          ],
        ),
      ],
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar();

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:${m.padLeft(2, '0')}:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final player = controller.player;
    return StreamBuilder<Duration?>(
      stream: player.durationStream,
      builder: (context, durSnap) {
        final total = durSnap.data ?? Duration.zero;
        final maxMs = total.inMilliseconds.toDouble();
        return StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, posSnap) {
            final pos = posSnap.data ?? Duration.zero;
            final value = (_drag ?? pos.inMilliseconds.toDouble())
                .clamp(0.0, maxMs > 0 ? maxMs : 1.0);
            return Column(
              children: [
                Slider(
                  value: value,
                  max: maxMs > 0 ? maxMs : 1.0,
                  onChanged: maxMs > 0
                      ? (v) => setState(() => _drag = v)
                      : null,
                  onChangeEnd: (v) async {
                    await player.seek(Duration(milliseconds: v.round()));
                    setState(() => _drag = null);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_fmt(Duration(milliseconds: value.round()))),
                      Text(_fmt(total)),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
