import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Public Firebase client configuration for the registered web and Android apps.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      const webAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID',
          defaultValue: '1:712496758614:web:075fbf570ed81fa47fa0f7');
      return FirebaseOptions(
        apiKey: 'AIzaSyDuIp0Sa-tpRqCYqjYs6i0MvUCzGst4n4g',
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
