import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;
import '../firebase_options.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  Future<UserCredential> signUp(String name, String email, String password) async {
    // Ensure Firebase is initialized and has at least one app configured.
    // Debug: surface Firebase apps and default options to help troubleshooting.
    final apps = Firebase.apps;
    try {
      print('DEBUG: Firebase.apps count=${apps.length}');
      if (apps.isNotEmpty) {
        final opts = apps.first.options;
        print('DEBUG: Firebase default app options: apiKey=${opts.apiKey}, appId=${opts.appId}, projectId=${opts.projectId}');
      }
    } catch (e) {
      print('DEBUG: error reading Firebase app/options: $e');
    }

    if (apps.isEmpty) {
      throw FirebaseAuthException(code: 'no-firebase', message: 'Firebase non initialisé (Firebase.apps is empty)');
    }
    try {
      // Protect network calls with timeouts so UI doesn't hang indefinitely.
      final cred = await _auth
          .createUserWithEmailAndPassword(email: email, password: password)
          .timeout(const Duration(seconds: 20), onTimeout: () {
        throw FirebaseAuthException(code: 'timeout', message: 'Authentication timed out');
      });

      final user = cred.user!;

      // Attempt to update display name, but don't block longer than a short timeout.
      try {
        await user.updateDisplayName(name).timeout(const Duration(seconds: 8));
      } catch (e) {
        // non-fatal: continue even if display name update times out or fails
        print('DEBUG: updateDisplayName failed/timeout: $e');
      }

      // Write profile to Realtime Database via REST API. Use ID token for auth.
      try {
        final idToken = await user.getIdToken();
        final projectId = DefaultFirebaseOptions.currentPlatform.projectId;
        final url = Uri.parse('https://$projectId-default-rtdb.firebaseio.com/users/${user.uid}.json?auth=$idToken');
        final body = jsonEncode({
          'name': name,
          'email': email,
          'settings': {'notifications': true, 'tts': true, 'theme': 'light'}
        });
        final resp = await http.post(url, body: body).timeout(const Duration(seconds: 20));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          print('DEBUG: Realtime DB REST write succeeded for uid=${user.uid}');
        } else {
          print('DEBUG: Realtime DB REST write returned ${resp.statusCode}: ${resp.body}');
        }
      } catch (e) {
        print('DEBUG: Realtime DB REST write failed or timed out for uid=${user.uid}: $e');
      }

      return cred;
    } on FirebaseAuthException {
      rethrow; // preserve FirebaseAuthException for UI handling
    } catch (e) {
      // Surface configuration-specific errors with actionable guidance
      final msg = e.toString();
      if (msg.contains('CONFIGURATION_NOT_FOUND') || msg.toLowerCase().contains('configuration_not_found')) {
        throw FirebaseAuthException(
            code: 'configuration-not-found',
            message:
                'Configuration Firebase manquante pour Android. Ajoutez le SHA-1/SHA-256 de l\'APK dans la console Firebase, activez Play Integrity / reCAPTCHA si nécessaire, puis téléchargez un nouveau google-services.json.');
      }
      // Wrap other errors to surface details in UI
      throw FirebaseAuthException(code: 'internal-error', message: msg);
    }
  }

  Future<UserCredential> signIn(String email, String password) async {
    return await _auth.signInWithEmailAndPassword(email: email, password: password);
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }

  Future<void> updateProfile({String? name, String? email}) async {
    final user = _auth.currentUser;
    if (user == null) throw FirebaseAuthException(code: 'no-user', message: 'Utilisateur non connecté');
    if (name != null) await user.updateDisplayName(name);
    // Note: updating the Auth email may require reauthentication and
    // the method name/availability can differ across firebase_auth versions.
    // To avoid SDK incompatibilities here we update the email in Firestore only.
    final updates = <String, dynamic>{};
    if (name != null) updates['name'] = name;
    if (email != null) updates['email'] = email;
    if (updates.isNotEmpty) {
      try {
        final idToken = await user.getIdToken();
        final projectId = DefaultFirebaseOptions.currentPlatform.projectId;
        final url = Uri.parse('https://$projectId-default-rtdb.firebaseio.com/users/${user.uid}.json?auth=$idToken');
        final resp = await http.patch(url, body: jsonEncode(updates)).timeout(const Duration(seconds: 12));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          print('DEBUG: Realtime DB REST patch succeeded for uid=${user.uid}');
        } else {
          print('DEBUG: Realtime DB REST patch returned ${resp.statusCode}: ${resp.body}');
        }
      } catch (e) {
        print('DEBUG: Realtime DB REST patch failed for uid=${user.uid}: $e');
      }
    }
  }

  Future<void> changePassword(String currentPassword, String newPassword) async {
    final user = _auth.currentUser;
    if (user == null) throw FirebaseAuthException(code: 'no-user', message: 'Utilisateur non connecté');
    final cred = EmailAuthProvider.credential(email: user.email!, password: currentPassword);
    await user.reauthenticateWithCredential(cred);
    await user.updatePassword(newPassword);
  }

  Future<void> deleteAccount(String currentPassword) async {
    final user = _auth.currentUser;
    if (user == null) throw FirebaseAuthException(code: 'no-user', message: 'Utilisateur non connecté');
    final cred = EmailAuthProvider.credential(email: user.email!, password: currentPassword);
    await user.reauthenticateWithCredential(cred);
    try {
      final idToken = await user.getIdToken();
      final projectId = DefaultFirebaseOptions.currentPlatform.projectId;
      final url = Uri.parse('https://$projectId-default-rtdb.firebaseio.com/users/${user.uid}.json?auth=$idToken');
      final resp = await http.delete(url).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        print('DEBUG: Realtime DB REST delete succeeded for uid=${user.uid}');
      } else {
        print('DEBUG: Realtime DB REST delete returned ${resp.statusCode}: ${resp.body}');
      }
    } catch (e) {
      print('DEBUG: Realtime DB REST delete failed for uid=${user.uid}: $e');
    }

    await user.delete();
  }
}
