import 'services/cloudinary_upload_service.dart';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
import 'services/audio_handler.dart';
import 'providers/auth_provider.dart';
import 'providers/audio_provider.dart';
import 'providers/playlist_provider.dart';
import 'providers/download_provider.dart';
import 'theme/app_theme.dart';
import 'views/home_screen.dart';

late TuneWorldAudioHandler _audioHandler;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Initialize background audio handler for system notification bar controls
  _audioHandler = (await initAudioService()) as TuneWorldAudioHandler;

  runApp(const TuneWorldApp());
}

class TuneWorldApp extends StatelessWidget {
  const TuneWorldApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => AudioProvider()),
        ChangeNotifierProvider(create: (_) => PlaylistProvider()),
        ChangeNotifierProvider(create: (_) => DownloadProvider()),
      ],
      child: MaterialApp(
        title: 'Tune World',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        builder: (context, child) => Stack(
          children: [
            child!,
            ValueListenableBuilder(
              valueListenable: CloudinaryUploadService.imageProgress,
              builder: (_, progress, __) {
                if (progress == null) return const SizedBox.shrink();
                final ratio = progress.sent / progress.total;
                return Positioned(
                  bottom: 16,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    child: Material(
                      color: AppTheme.cardBg,
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(progress.name),
                            LinearProgressIndicator(value: ratio),
                            Text(
                              '${progress.session.status} · ${(ratio * 100).floor()}% · ${(progress.sent / 1048576).toStringAsFixed(2)} / ${(progress.total / 1048576).toStringAsFixed(2)} MiB',
                            ),
                            TextButton(
                              onPressed: () =>
                                  progress.session.cancelToken.cancel(),
                              child: const Text('Cancel'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        home: HomeScreen(key: HomeScreen.shellKey, audioHandler: _audioHandler),
      ),
    );
  }
}
