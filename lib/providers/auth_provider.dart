import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/user_model.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance {
    _initialize();
  }

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  StreamSubscription<User?>? _authSubscription;

  UserModel? _user;
  bool _isVerifying = true;
  bool _isLoading = false;
  String? _errorMessage;

  // Kept as a compatibility accessor for existing widgets/providers; this is
  // the Firebase UID, never a JWT or an authorization secret.
  String? get token => _auth.currentUser?.uid;
  UserModel? get user => _user;
  bool get isVerifying => _isVerifying;
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _auth.currentUser != null && _user != null;
  String? get errorMessage => _errorMessage;

  Future<void> _initialize() async {
    try {
      if (!kIsWeb) await GoogleSignIn.instance.initialize();
      _authSubscription = _auth.authStateChanges().listen(
        (firebaseUser) => _onAuthChanged(firebaseUser),
        onError: (Object error) {
          _errorMessage = 'Could not restore your sign-in session.';
          _isVerifying = false;
          notifyListeners();
        },
      );
    } catch (error) {
      _errorMessage = _friendlyError(error);
      _isVerifying = false;
      notifyListeners();
    }
  }

  Future<void> _onAuthChanged(User? firebaseUser) async {
    _isVerifying = true;
    notifyListeners();
    try {
      if (firebaseUser == null) {
        _user = null;
      } else {
        await _ensureUserProfile(firebaseUser);
        final snapshot = await _firestore
            .collection('users')
            .doc(firebaseUser.uid)
            .get();
        final data = snapshot.data() ?? <String, dynamic>{};
        _user = UserModel(
          id: firebaseUser.uid,
          name: (data['name'] as String?) ?? firebaseUser.displayName ?? '',
          email: firebaseUser.email ?? (data['email'] as String? ?? ''),
          createdAt: _dateValue(data['createdAt']),
        );
      }
      _errorMessage = null;
    } catch (error) {
      _user = null;
      _errorMessage = _friendlyError(error);
    } finally {
      _isVerifying = false;
      notifyListeners();
    }
  }

  Future<void> _ensureUserProfile(User firebaseUser) async {
    final ref = _firestore.collection('users').doc(firebaseUser.uid);
    final existing = await ref.get();
    if (existing.exists) return;

    await ref.set({
      'name': firebaseUser.displayName ?? '',
      'email': firebaseUser.email ?? '',
      'photoUrl': firebaseUser.photoURL,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<bool> signInWithGoogle() async {
    _setLoading(true);
    try {
      if (kIsWeb) {
        await _auth.signInWithPopup(GoogleAuthProvider());
      } else {
        final account = await GoogleSignIn.instance.authenticate();
        final idToken = account.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw FirebaseAuthException(
            code: 'missing-google-token',
            message: 'Google did not return a sign-in token. Try again.',
          );
        }
        final credential = GoogleAuthProvider.credential(idToken: idToken);
        await _auth.signInWithCredential(credential);
      }
      return true;
    } catch (error) {
      _errorMessage = _friendlyError(error);
      notifyListeners();
      return false;
    } finally {
      _setLoading(false);
    }
  }

  /// Legacy users prove control with their existing password before linking
  /// Google. A client-provided email alone is never used to claim an account.
  Future<bool> verifyLegacyAccount(String email, String password) async {
    _setLoading(true);
    try {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      return true;
    } catch (error) {
      _errorMessage = _friendlyError(error);
      notifyListeners();
      return false;
    } finally {
      _setLoading(false);
    }
  }

  Future<bool> linkGoogleToCurrentAccount() async {
    final current = _auth.currentUser;
    if (current == null) {
      _errorMessage = 'Verify your existing account before linking Google.';
      notifyListeners();
      return false;
    }

    _setLoading(true);
    try {
      if (kIsWeb) {
        await current.linkWithPopup(GoogleAuthProvider());
      } else {
        final account = await GoogleSignIn.instance.authenticate();
        final idToken = account.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw FirebaseAuthException(code: 'missing-google-token');
        }
        await current.linkWithCredential(
          GoogleAuthProvider.credential(idToken: idToken),
        );
      }
      _errorMessage = null;
      return true;
    } catch (error) {
      _errorMessage = _friendlyError(error);
      notifyListeners();
      return false;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> logout() async {
    await _auth.signOut();
    if (!kIsWeb) await GoogleSignIn.instance.signOut();
    _user = null;
    _errorMessage = null;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  static DateTime? _dateValue(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static String _friendlyError(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'popup-closed-by-user':
        case 'cancelled-popup-request':
          return 'Sign-in was cancelled.';
        case 'account-exists-with-different-credential':
          return 'This email already has a Tune World account. Verify it with your existing password, then link Google.';
        case 'wrong-password':
        case 'invalid-credential':
          return 'That email and password do not match an existing account.';
        case 'user-not-found':
          return 'No existing account was found for that email.';
        case 'network-request-failed':
          return 'Connection failed. Check your internet and try again.';
        case 'unauthorized-domain':
          return 'This browser domain is not authorized for Firebase sign-in.';
      }
      return error.message ?? 'Sign-in failed. Please try again.';
    }
    return 'Sign-in failed. Please try again.';
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}
