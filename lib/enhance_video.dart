import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter_media_store/flutter_media_store.dart';
import 'package:path/path.dart' as p;

class EnhanceVideoPage extends StatefulWidget {
  final File originalFile;
  final File compressedFile;

  const EnhanceVideoPage({
    super.key,
    required this.originalFile,
    required this.compressedFile,
  });

  @override
  State<EnhanceVideoPage> createState() => _EnhanceVideoPageState();
}

class _EnhanceVideoPageState extends State<EnhanceVideoPage> {
  File? _enhancedFile;
  VideoPlayerController? _originalController;
  VideoPlayerController? _compressedController;
  VideoPlayerController? _enhancedController;

  bool _isEnhancing = false;

  @override
  void initState() {
    super.initState();
    _initializeVideos(); // setup original + compressed video players
    _enhanceVideo();     // kick off enhancement right away
  }

  @override
  void dispose() {
    // clean up controllers
    _originalController?.dispose();
    _compressedController?.dispose();
    _enhancedController?.dispose();
    super.dispose();
  }

  Future<void> _initializeVideos() async {
    // init controllers for original + compressed
    _originalController = await _initController(widget.originalFile);
    _compressedController = await _initController(widget.compressedFile);
    setState(() {});
  }

  Future<VideoPlayerController> _initController(File file) async {
    // helper: init + autoplay + loop
    final controller = VideoPlayerController.file(file);
    await controller.initialize();
    controller.setLooping(true);
    controller.play();
    return controller;
  }

  Future<void> _save() async {
    if (_enhancedFile == null) return;

    final flutterMediaStorePlugin = FlutterMediaStore();

    try {
      final filePath = _enhancedFile?.path;
      final fileName = p.basename(filePath!);
      final mimeType = 'video/mp4';
      final rootFolderName = 'Movies';
      final folderName = 'EnhancedVideos';

      final fileData = await _enhancedFile!.readAsBytes();

      // save enhanced file to MediaStore
      await flutterMediaStorePlugin.saveFile(
        fileData: fileData,
        mimeType: mimeType,
        rootFolderName: rootFolderName,
        folderName: folderName,
        fileName: fileName,
        onSuccess: (String uri, String filePath) async {
          print('✅ File saved successfully: $filePath');
          print('📎 URI: $uri');

          // demo: append data after save
          await flutterMediaStorePlugin.appendDataToFile(
            uri: uri,
            fileData: fileData,
            onSuccess: (result) {
              print('🔁 Appended successfully: $result');
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Video saved & appended to MediaStore')),
              );
            },
            onError: (errorMessage) {
              print('⚠️ Append failed: $errorMessage');
              _showError('Append failed: $errorMessage');
            },
          );
        },
        onError: (String errorMessage) {
          print('❌ Save failed: $errorMessage');
          _showError('Save failed: $errorMessage');
        },
      );
    } catch (e) {
      print('❌ Error during save: ${e.toString()}');
      _showError('Exception: ${e.toString()}');
    }
  }

  void _showError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  Future<void> _enhanceVideo() async {
    setState(() => _isEnhancing = true);

    try {
      final tempDir = await getTemporaryDirectory();
      final outputPath = path.join(
        tempDir.path,
        '${path.basenameWithoutExtension(widget.compressedFile.path)}_enhanced.mp4',
      );

      /// ffmpeg enhancement filters
      final command = [
        '-y',
        '-i', widget.compressedFile.path,
        '-vf',
        // denoise + deblock + sharpen + eq tweaks
        "hqdn3d=0.7:0.7:4:4,deblock,unsharp=7:7:1.0:5:5:0.8,eq=contrast=1.15:brightness=0.04:saturation=1.2",
        '-c:v', 'libx264',
        '-preset', 'slow',
        '-crf', '18',
        '-pix_fmt', 'yuv420p',
        '-c:a', 'copy',
        outputPath,
      ].join(' ');

      final session = await FFmpegKit.execute(command);
      final returnCode = await session.getReturnCode();

      if (ReturnCode.isSuccess(returnCode)) {
        final file = File(outputPath);
        if (!file.existsSync()) {
          throw Exception('Enhanced video not created.');
        }
        _enhancedFile = file;
        _enhancedController = await _initController(file);
        setState(() {});
        await _save();
      } else {
        final logs = await session.getAllLogsAsString();
        debugPrint('Enhancement failed: $logs');
        _showSnackBar('Enhancement failed');
      }
    } catch (e) {
      debugPrint('Enhancement error: $e');
      _showSnackBar('Error enhancing video');
    } finally {
      setState(() => _isEnhancing = false);
    }
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildVideoWithControls(String label, File file, VideoPlayerController? controller) {
    final fileSizeMB = (file.lengthSync() / (1024 * 1024)).toStringAsFixed(2);

    // card: video preview + play/pause
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            Text(label, style: Theme.of(context).textTheme.titleMedium),
            Text('Size: $fileSizeMB MB', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            if (controller == null || !controller.value.isInitialized)
              const AspectRatio(
                aspectRatio: 16 / 9,
                child: Center(child: CircularProgressIndicator()),
              )
            else
              AspectRatio(
                aspectRatio: controller.value.aspectRatio,
                child: VideoPlayer(controller),
              ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: () {
                if (controller.value.isPlaying) {
                  controller.pause();
                } else {
                  controller.play();
                }
                setState(() {});
              },
              icon: Icon(
                controller!.value.isPlaying ? Icons.pause : Icons.play_arrow,
              ),
              label: Text(controller.value.isPlaying ? 'Pause' : 'Play'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // scaffold: shows progress or video previews
    return Scaffold(
      appBar: AppBar(title: const Text('✨ Enhance Video')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: _isEnhancing
            ? const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Enhancing video...'),
            ],
          ),
        )
            : SingleChildScrollView(
          child: Column(
            children: [
              _buildVideoWithControls(
                'Original Video',
                widget.originalFile,
                _originalController,
              ),
              const SizedBox(height: 16),
              _buildVideoWithControls(
                'Compressed Video',
                widget.compressedFile,
                _compressedController,
              ),
              const SizedBox(height: 16),
              if (_enhancedFile != null)
                _buildVideoWithControls(
                  'Enhanced Video',
                  _enhancedFile!,
                  _enhancedController,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
