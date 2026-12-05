import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Android options come from the registered Android app's google-services.json.
/// Register a Web app in the same Firebase project and run `flutterfire
/// configure` to replace this file with the generated cross-platform options.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      const webAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
      if (webAppId.isEmpty) {
        throw UnsupportedError(
          'Register Tune World as a Web app in tune-world-shashi and run flutterfire configure.',
        );
      }
      return FirebaseOptions(
        apiKey: 'AIzaSyAwp9rtAjTtFmJUe1s1VFEK_RwidBPjrHs',
        appId: webAppId,
        authDomain: 'tune-world-shashi.firebaseapp.com',
        messagingSenderId: '712496758614',
        projectId: 'tune-world-shashi',
        storageBucket: 'tune-world-shashi.firebasestorage.app',
      );
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return const FirebaseOptions(
          apiKey: 'AIzaSyAwp9rtAjTtFmJUe1s1VFEK_RwidBPjrHs',
          appId: '1:712496758614:android:ea31b65ff7a49f707fa0f7',
          messagingSenderId: '712496758614',
          projectId: 'tune-world-shashi',
          storageBucket: 'tune-world-shashi.firebasestorage.app',
        );
      default:
        throw UnsupportedError('Firebase is not configured for this platform.');
    }
  }
}
