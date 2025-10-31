import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter_media_store/flutter_media_store.dart';
import 'package:path/path.dart' as p;

import 'enhance_video.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized(); // make sure bindings ready before run
  runApp(const VideoCompressorApp());        // start app
}

class VideoCompressorApp extends StatelessWidget {
  const VideoCompressorApp({super.key});

  @override
  Widget build(BuildContext context) {
    // theme + home page setup
    return MaterialApp(
      title: 'Advanced Video Compressor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blueGrey,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blueGrey,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: const VideoCompressorPage(),
    );
  }
}

class VideoCompressorPage extends StatefulWidget {
  const VideoCompressorPage({super.key});

  @override
  State<VideoCompressorPage> createState() => _VideoCompressorPageState();
}

class _VideoCompressorPageState extends State<VideoCompressorPage> {
  File? _originalVideoFile;
  File? _compressedVideoFile;
  VideoPlayerController? _originalController;
  VideoPlayerController? _compressedController;
  double? _originalSizeMB;
  double? _compressedSizeMB;
  bool _isCompressing = false;
  bool _useHardwareAcceleration = false;

  // quality presets + custom option
  final List<String> _qualityPresets = ['Maximum Compression', 'Balanced', 'Premium Quality', 'Custom'];
  String _selectedQuality = 'Balanced';

  // custom quality defaults
  double _crfValue = 28.0;
  int _resolutionHeight = 720;
  bool _keepAudio = false;
  String _selectedCodec = 'libx264';
  String _selectedPreset = 'medium';

  // preset config map
  final Map<String, Map<String, dynamic>> _compressionSettings = {
    'Maximum Compression': {
      'crf': 34,
      'preset': 'superfast',
      'scale': -1,
      'audio': false,
      'codec': 'libx264',
      'tune': 'film',
      'profile': 'baseline',
      'extra': '-movflags +faststart -pix_fmt yuv420p',
    },
    'Balanced': {
      'crf': 28,
      'preset': 'medium',
      'scale': 720,
      'audio': true,
      'codec': 'libx264',
      'tune': 'film',
      'profile': 'main',
      'extra': '-movflags +faststart -pix_fmt yuv420p -x264-params ref=4',
    },
    'Premium Quality': {
      'crf': 22,
      'preset': 'slow',
      'scale': 1080,
      'audio': true,
      'codec': 'libx264',
      'tune': 'ssim',
      'profile': 'main',
      'extra': '-movflags +faststart -pix_fmt yuv420p',
    },
  };

  @override
  void dispose() {
    FFmpegKit.cancel(); // cancel any running ffmpeg jobs
    _originalController?.dispose();
    _compressedController?.dispose();
    _cleanupTempFiles(); // clean old compressed file
    super.dispose();
  }

  void _cleanupTempFiles() {
    try {
      if (_compressedVideoFile != null && _compressedVideoFile!.existsSync()) {
        _compressedVideoFile!.deleteSync(); // delete leftover temp file
      }
    } catch (e) {
      debugPrint('Error cleaning temp files: $e');
    }
  }

  Future<void> _pickVideo() async {
    try {
      // file picker dialog
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        allowMultiple: false,
      );

      if (result == null || result.files.isEmpty) return;

      final videoPath = result.files.single.path;
      if (videoPath == null) {
        _showError('Failed to get file path.');
        return;
      }

      final videoFile = File(videoPath);
      if (!videoFile.existsSync()) {
        _showError('Selected file does not exist.');
        return;
      }

      // reset old controllers
      _originalController?.dispose();
      _compressedController?.dispose();

      // setup new controller
      final newOriginalController = await _initializeVideoController(videoFile);

      setState(() {
        _originalVideoFile = videoFile;
        _originalController = newOriginalController;
        _originalSizeMB = videoFile.lengthSync() / (1024 * 1024);
        _compressedVideoFile = null;
        _compressedController = null;
        _compressedSizeMB = null;
      });
    } catch (e) {
      _showError('Error picking video: ${e.toString()}');
    }
  }

  void _showError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  Future<VideoPlayerController> _initializeVideoController(File file) async {
    try {
      // setup looping autoplay video
      final controller = VideoPlayerController.file(file);
      await controller.initialize();
      controller.setLooping(true);
      await controller.play();
      return controller;
    } catch (e) {
      _showError('Video initialization failed: ${e.toString()}');
      rethrow;
    }
  }

  Future<void> _save() async {
    if (_compressedVideoFile == null) return;

    final flutterMediaStorePlugin = FlutterMediaStore();

    try {
      // prepare data for MediaStore
      final filePath = _compressedVideoFile!.path;
      final fileName = p.basename(filePath);
      final mimeType = 'video/mp4';
      final rootFolderName = 'Movies';
      final folderName = 'CompressedVideos';

      final fileData = await _compressedVideoFile!.readAsBytes();

      // save to MediaStore
      await flutterMediaStorePlugin.saveFile(
        fileData: fileData,
        mimeType: mimeType,
        rootFolderName: rootFolderName,
        folderName: folderName,
        fileName: fileName,
        onSuccess: (String uri, String filePath) async {
          print('✅ File saved successfully: $filePath');
          print('📎 URI: $uri');

          // demo append after save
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

  Future<void> _compressVideo() async {
    if (_originalVideoFile == null || !_originalVideoFile!.existsSync()) {
      _showError('Original video file not found');
      return;
    }

    setState(() {
      _isCompressing = true;
      _compressedController?.dispose();
      _compressedController = null;
    });

    try {
      final tempDir = await getTemporaryDirectory();
      final inputPath = _originalVideoFile!.path;
      final outputPath = '${tempDir.path}/${path.basenameWithoutExtension(inputPath)}_compressed.mp4';

      String command;

      // pick ffmpeg cmd based on preset/custom
      if (_selectedQuality == 'Custom') {
        command = _buildCustomCommand(inputPath, outputPath);
      } else {
        command = _buildPresetCommand(inputPath, outputPath);
      }

      debugPrint('Executing FFmpeg command: $command');

      final session = await FFmpegKit.execute(command);
      final returnCode = await session.getReturnCode();

      if (ReturnCode.isSuccess(returnCode)) {
        final compressedFile = File(outputPath);
        if (!compressedFile.existsSync()) {
          throw Exception('Compressed file not created');
        }

        // setup compressed player
        final newCompressedController = await _initializeVideoController(compressedFile);

        setState(() {
          _compressedVideoFile = compressedFile;
          _compressedController = newCompressedController;
          _compressedSizeMB = compressedFile.lengthSync() / (1024 * 1024);
        });
        await _save();
      } else {
        final logs = await session.getAllLogsAsString();
        debugPrint('FFmpeg error logs: $logs');
        _showError('Compression failed. Error code: ${returnCode?.getValue()}');
      }
    } catch (e) {
      debugPrint('Compression error: $e');
      _showError('Error compressing video: ${e.toString()}');
    } finally {
      if (mounted) {
        setState(() {
          _isCompressing = false;
        });
      }
    }
  }

  String _buildPresetCommand(String inputPath, String outputPath) {
    // build ffmpeg args from preset map
    final settings = _compressionSettings[_selectedQuality]!;
    final crf = settings['crf'] as int;
    final preset = settings['preset'] as String;
    final scale = settings['scale'] as int;
    final keepAudio = settings['audio'] as bool;
    final codec = settings['codec'] as String;
    final tune = settings['tune'] as String;
    final profile = settings['profile'] as String;
    final extra = settings['extra'] as String;

    return [
      '-y',
      if (_useHardwareAcceleration) '-hwaccel auto',
      '-i', inputPath,
      '-c:v', codec,
      '-preset', preset,
      '-crf', crf.toString(),
      '-tune', tune,
      '-profile:v', profile,
      '-vf', 'scale=-2:$scale',
      if (!keepAudio) '-an',
      if (keepAudio) '-c:a', if (keepAudio) 'aac', if (keepAudio) '-b:a', if (keepAudio) '192k',
      extra,
      outputPath
    ].where((part) => part.isNotEmpty).join(' ');
  }

  String _buildCustomCommand(String inputPath, String outputPath) {
    // build ffmpeg args from user custom values
    return [
      '-y',
      if (_useHardwareAcceleration) '-hwaccel auto',
      '-i', inputPath,
      '-c:v', _selectedCodec,
      '-preset', _selectedPreset,
      '-crf', _crfValue.toStringAsFixed(0),
      '-vf', 'scale=-2:$_resolutionHeight',
      if (!_keepAudio) '-an',
      if (_keepAudio) '-c:a', if (_keepAudio) 'aac', if (_keepAudio) '-b:a', if (_keepAudio) '192k',
      '-movflags', '+faststart',
      '-pix_fmt', 'yuv420p',
      outputPath
    ].where((part) => part.isNotEmpty).join(' ');
  }

  @override
  Widget build(BuildContext context) {
    // scaffold with controls, quality selectors, video players
    return Scaffold(
      appBar: AppBar(
        title: const Text('🎬 Video Compressor'),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: _showCompressionInfo,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Center(
          child: Column(
            children: [
              _buildPickerButtons(),
              const SizedBox(height: 16),
              _buildQualitySelector(),
              if (_selectedQuality == 'Custom') ...[
                const SizedBox(height: 16),
                _buildCustomControls(),
              ],
              const SizedBox(height: 16),
              _buildAdvancedOptions(),
              const SizedBox(height: 16),
              _buildVideoDisplay(),
            ],
          ),
        ),
      ),
    );
  }

  void _showCompressionInfo() {
    // popup with tips
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Compression Tips'),
        content: const SingleChildScrollView(
          child: Text(
            'For best results:\n\n'
                '• Use H.265 (libx265) for better compression (but slower)\n'
                '• CRF 18-22 for high quality, 23-28 for balanced, 29+ for small files\n'
                '• "Slow" preset gives better compression but takes longer\n'
                '• 720p is often the best balance between quality and size\n\n'
                'Note: Hardware acceleration may not work on all devices',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _buildQualitySelector() {
    // dropdown for presets + description
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Compression Quality',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _selectedQuality,
              items: _qualityPresets.map((String value) {
                return DropdownMenuItem<String>(
                  value: value,
                  child: Text(value),
                );
              }).toList(),
              onChanged: _isCompressing
                  ? null
                  : (String? newValue) {
                setState(() {
                  _selectedQuality = newValue!;
                  // sync custom controls with preset if switched
                  if (newValue != 'Custom' && _compressionSettings.containsKey(newValue)) {
                    final settings = _compressionSettings[newValue]!;
                    _crfValue = (settings['crf'] as int).toDouble();
                    _resolutionHeight = settings['scale'] as int;
                    _keepAudio = settings['audio'] as bool;
                    _selectedCodec = settings['codec'] as String;
                    _selectedPreset = settings['preset'] as String;
                  }
                });
              },
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _getQualityDescription(_selectedQuality),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomControls() {
    // sliders + dropdowns for custom CRF, resolution, codec, preset
    return Card(
        elevation: 2,
        child: Padding(
        padding: const EdgeInsets.all(12.0),
    child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
    Text(
    'Custom Settings',
    style: Theme.of(context).textTheme.titleSmall,
    ),
    const SizedBox(height: 12),
    Row(
    children: [
    Expanded(
    child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
    Text('CRF: ${_crfValue.toInt()}'),
    Slider(
    value: _crfValue,
    min: 18,
    max: 36,
    divisions: 18,
    label: _crfValue.toInt().toString(),
    onChanged: (value) => setState(() => _crfValue = value),
    ),
    ],
    ),
    ),
    const SizedBox(width: 16),
    Expanded(
    child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
    Text('Resolution: ${_resolutionHeight}p'),
    Slider(
    value: _resolutionHeight.toDouble(),
    min: 360,
    max: 1080,
    divisions: 5,
    label: '${_resolutionHeight}p',
    onChanged: (value) => setState(() => _resolutionHeight = value.toInt()),
    ),
    ],
    ),
    ),
    ],
    ),
    const SizedBox(height: 12),
    Row(
    children: [
    Expanded(
    child: DropdownButtonFormField<String>(
    value: _selectedCodec,
    items: ['libx264', 'libx265', 'libvpx-vp9'].map((String value) {
    return DropdownMenuItem<String>(
    value: value,
    child: Text(value),
    );
    }).toList(),
    onChanged: (String? newValue) {
    setState(() {
    _selectedCodec = newValue!;
    });
    },
    decoration: const InputDecoration(
    labelText: 'Codec',
    border: OutlineInputBorder(),
    ),
    ),
    ),
    const SizedBox(width: 16),
    Expanded(
    child: DropdownButtonFormField<String>(
    value: _selectedPreset,
    items: ['ultrafast', 'superfast', 'veryfast', 'faster', 'fast', 'medium', 'slow', 'slower', 'veryslow'].map((String value) {
    return DropdownMenuItem<String>(
    value: value,
    child: Text(value),
    );
    }).toList(),
    onChanged: (String? newValue) {
    setState(() {
    _selectedPreset = newValue!;
    });
    },
    decoration: const InputDecoration(
    labelText: 'Preset',
    border: OutlineInputBorder(),
    ),
    ),
    ),
    ],
    ),
    const SizedBox(height: 12),
    SwitchListTile(
    title: const Text('Keep Audio'),
    value: _keepAudio,
    onChanged: (value) => setState(() => _keepAudio = value),
    ),
    ],
    ),
        ),);

  }

  Widget _buildAdvancedOptions() {
    // toggle for hardware accel
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Advanced Options',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('Hardware Acceleration'),
              subtitle: const Text('Faster but may reduce quality'),
              value: _useHardwareAcceleration,
              onChanged: _isCompressing
                  ? null
                  : (value) => setState(() => _useHardwareAcceleration = value),
            ),
          ],
        ),
      ),
    );
  }

  String _getQualityDescription(String quality) {
    // quick text summary for each preset
    switch (quality) {
      case 'Maximum Compression':
        return 'Smallest files (480p, no audio, CRF 34)';
      case 'Balanced':
        return 'Best compromise (720p, with audio, CRF 26)';
      case 'Premium Quality':
        return 'Best quality (1080p, H.265, with audio, CRF 20)';
      case 'Custom':
        return 'Custom settings (CRF ${_crfValue.toInt()}, ${_resolutionHeight}p)';
      default:
        return '';
    }
  }

  Widget _buildPickerButtons() {
    // button for picking video file
    return Wrap(
      spacing: 12.0,
      runSpacing: 12.0,
      alignment: WrapAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: _pickVideo,
          icon: const Icon(Icons.video_library_rounded),
          label: const Text('Pick Video'),
        ),
      ],
    );
  }

  Widget _buildVideoDisplay() {
    // case: no video selected yet
    if (_originalVideoFile == null) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 48.0),
        child: Column(
          children: [
            Icon(
              Icons.video_call_rounded,
              size: 64,
              color: Theme.of(context).colorScheme.secondary,
            ),
            const SizedBox(height: 16),
            Text(
              'No video selected yet.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Pick a video to get started!',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    // case: compressed file exists → show Enhance button
    if (_compressedVideoFile != null) {
      return ElevatedButton.icon(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => EnhanceVideoPage(
                originalFile: _originalVideoFile!,
                compressedFile: _compressedVideoFile!,
              ),
            ),
          );
        },
        icon: const Icon(Icons.enhance_photo_translate),
        label: const Text('Enhance Video'),
      );
    }

    // case: video selected but not compressed yet
    return Column(
      children: [
        ElevatedButton.icon(
          onPressed: _isCompressing ? null : _compressVideo,
          icon: const Icon(Icons.compress_rounded),
          label: Text('Compress Video (${_selectedQuality})'),
        ),
        const SizedBox(height: 24),

        // compression progress indicator
        if (_isCompressing)
          const Padding(
            padding: EdgeInsets.all(32.0),
            child: Column(
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Compressing with FFmpeg...'),
              ],
            ),
          ),

        // players for original + compressed previews
        Wrap(
          spacing: 16.0,
          runSpacing: 16.0,
          alignment: WrapAlignment.center,
          children: [
            if (_originalController != null)
              _buildVideoPlayerWidget(
                title: 'Original Video',
                controller: _originalController!,
                fileSizeMB: _originalSizeMB,
              ),
            if (_compressedController != null)
              _buildVideoPlayerWidget(
                title: 'Compressed (${_selectedQuality})',
                controller: _compressedController!,
                fileSizeMB: _compressedSizeMB,
                originalSizeMB: _originalSizeMB,
              ),
          ],
        )
      ],
    );
  }

  Widget _buildVideoPlayerWidget({
    required String title,
    required VideoPlayerController controller,
    required double? fileSizeMB,
    double? originalSizeMB,
  }) {
    // calc size reduction % if both sizes known
    double reductionPercentage = 0;
    if (originalSizeMB != null && fileSizeMB != null && originalSizeMB > 0) {
      reductionPercentage = ((originalSizeMB - fileSizeMB) / originalSizeMB) * 100;
    }

    // card with video player + size info
    return Card(
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ValueListenableBuilder(
              valueListenable: controller,
              builder: (context, VideoPlayerValue value, child) {
                if (value.isInitialized) {
                  return AspectRatio(
                    aspectRatio: value.aspectRatio,
                    child: VideoPlayer(controller),
                  );
                }
                return const AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Center(child: CircularProgressIndicator()),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Size: ${fileSizeMB?.toStringAsFixed(2) ?? 'N/A'} MB',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (reductionPercentage > 0)
                    Flexible(
                      child: Text(
                        '(${reductionPercentage.toStringAsFixed(1)}% smaller)',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Colors.green.shade600,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
