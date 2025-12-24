import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'; // Clipboard
import 'package:permission_handler/permission_handler.dart';
import '../screens/app_drawer.dart';
import 'login.dart';
import '../services/auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'model_detail.dart';
import 'rag_page.dart';

class LandingPage extends StatefulWidget {
  const LandingPage({super.key});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> with TickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();
  final FlutterTts _tts = FlutterTts();
  final stt.SpeechToText _speech = stt.SpeechToText();

  bool _listening = false;
  String _status = 'inactive';
  static const Color mint = Color(0xFF00C78C);

  // Placeholder user info (editable)
  String _userFullName = 'Bjane Asmaa';
  String _userEmail = 'Bjane.asmaa@gmail.com';
  String? _avatarUrl = null;

  // New state
  bool _isLoading = false;
  String? _lastReply;
  String? _lastAiError;
  // runtime API key removed — we use local server (Cohere) only
  int _selectedIndex = 0;
  final List<Map<String, String>> _history = [];
  final List<String> _favorites = [];

  // Parameters / models
  final List<String> _models = ['gpt-4o-mini', 'gpt-4o', 'gpt-3.5-turbo'];
  String _selectedModel = 'gpt-4o-mini';
  final List<String> _languages = ['fr_FR', 'en_US'];
  String _selectedLanguage = 'fr_FR';

  // Settings state
  bool _notificationsEnabled = true;
  bool _useTts = true;
  bool _isDarkTheme = false;
  String _password = 'changeme'; // placeholder for simulation

  // Anim controllers
  late final AnimationController _micScaleCtrl;

  @override
  void initState() {
    super.initState();
    _initTts();
    _micScaleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    )..value = 1.0;
  }

  Future<bool> _ensureMicPermission() async {
    debugPrint('>>> check microphone permission start');
    final status = await Permission.microphone.status;
    debugPrint('>>> microphone status before request: $status');

    // déjà autorisé
    if (status.isGranted) {
      debugPrint('>>> microphone already granted');
      return true;
    }

    // définitivement refusé -> proposer d'ouvrir les paramètres
    if (status.isPermanentlyDenied) {
      debugPrint('>>> microphone permanently denied');
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Autorisation du micro', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          content: Text(
            'L\'accès au micro est désactivé. Ouvrir les paramètres de l\'application pour autoriser le micro ?',
            style: GoogleFonts.poppins(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('Annuler', style: GoogleFonts.poppins())),
            TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text('Paramètres', style: GoogleFonts.poppins())),
          ],
        ),
      );
      if (openSettings == true) await openAppSettings();
      return false;
    }

    // afficher un bref rationale puis demander
    final shouldRequest = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Autorisation du micro', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Text(
          'L\'application a besoin d\'accéder au micro pour la transcription vocale. Autoriser maintenant ?',
          style: GoogleFonts.poppins(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('Non', style: GoogleFonts.poppins())),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text('Oui', style: GoogleFonts.poppins())),
        ],
      ),
    );

    if (shouldRequest != true) {
      debugPrint('>>> user declined rationale dialog');
      return false;
    }

    // demande runtime
    final result = await Permission.microphone.request();
    debugPrint('>>> permission request result: $result');

    if (result.isGranted) {
      debugPrint('>>> permission granted after request');
      return true;
    }

    if (result.isPermanentlyDenied) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Permission micro refusée définitivement. Autorisez-la dans les paramètres.', style: GoogleFonts.poppins())),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Permission micro refusée.', style: GoogleFonts.poppins())),
      );
    }

    return result.isGranted;
  }

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage(_selectedLanguage.replaceAll('_', '-'));
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
    } catch (e) {
      debugPrint("Erreur TTS init: $e");
    }
  }

  Future<void> _speakText(String text) async {
    if (text.isEmpty) return;
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (e) {
      debugPrint('TTS error: $e');
    }
  }

  String _cleanReplyText(String raw) {
    if (raw.isEmpty) return raw;
    var s = raw;
    // If the response includes structured reprs like text="..." extract that
      // Try simple extraction of a quoted text= field (avoid complex regex issues)
      String? extracted;
      final idxDouble = s.indexOf('text="');
      if (idxDouble != -1) {
        final start = idxDouble + 6; // length of text="
        final end = s.indexOf('"', start);
        if (end > start) extracted = s.substring(start, end);
      } else {
        final idxSingle = s.indexOf("text='");
        if (idxSingle != -1) {
          final start = idxSingle + 6; // length of text='
          final end = s.indexOf("'", start);
          if (end > start) extracted = s.substring(start, end);
        }
      }
      if (extracted != null && extracted.isNotEmpty) {
        s = extracted.trim();
    }
    // Remove common noisy tokens and markdown
    s = s.replaceAll('***', '');
    s = s.replaceAll('___', '');
    s = s.replaceAll('**', '');
    s = s.replaceAll('__', '');
    // Unescape common newline sequences
    s = s.replaceAll('\\r\\n', '\n');
    s = s.replaceAll('\\n', '\n');
    s = s.replaceAll('\\r', '\n');
    s = s.replaceAll('\r\n', '\n');
    s = s.replaceAll('\n\n\n', '\n\n');
    // Trim and return first meaningful paragraph
    s = s.trim();
    final parts = s.split(RegExp(r'\n{2,}'));
    return parts.isNotEmpty ? parts.first.trim() : s;
  }

  Future<String?> _sendToGenAI(String prompt) async {
    // Use SERVER_URL from .env if provided so device/emulator can reach host.
    String base = 'http://127.0.0.1:5000';
    try {
      final fromEnv = dotenv.env['SERVER_URL'];
      if (fromEnv != null && fromEnv.isNotEmpty) {
        base = fromEnv;
      } else {
        if (!kIsWeb && Platform.isAndroid) {
          base = 'http://10.0.2.2:5000';
        } else {
          base = 'http://127.0.0.1:5000';
        }
      }
    } catch (_) {
      // ignore and use defaults
    }

    final uri = Uri.parse('$base/generate');
    final body = jsonEncode({'prompt': prompt, 'model': _selectedModel, 'lang': _selectedLanguage});
    try {
      final res = await http.post(uri, headers: {'Content-Type': 'application/json'}, body: body).timeout(const Duration(seconds: 12));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final map = jsonDecode(res.body) as Map<String, dynamic>;
        final text = map['text'] as String? ?? map['output'] as String? ?? null;
        if (text != null && text.isNotEmpty) return text;
        _lastAiError = 'Réponse vide du serveur local';
        return null;
      }
      debugPrint('Local GenAI error ${res.statusCode}: ${res.body}');
      _lastAiError = 'Serveur local GenAI erreur ${res.statusCode}';
      return null;
    } catch (e) {
      debugPrint('Local HTTP error: $e (url: $base)');
      _lastAiError = 'Impossible de contacter le serveur local';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Impossible de contacter le serveur local: $e (url: $base)', style: GoogleFonts.poppins())));
      }
      return null;
    }
  }

  Future<void> _submitAndAsk() async {
    final prompt = _controller.text.trim();
    if (prompt.isEmpty) return;
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
      _status = 'sending';
    });

    final reply = await _sendToGenAI(prompt);

    if (reply != null && reply.isNotEmpty) {
      final cleaned = _cleanReplyText(reply);
      _history.insert(0, {'prompt': prompt, 'reply': cleaned, 'time': DateTime.now().toIso8601String()});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Réponse AI reçue', style: GoogleFonts.poppins())),
        );
      }
      setState(() {
        _lastReply = cleaned;
      });
      await _speakText(cleaned);
    } else {
      final reason = _lastAiError ?? 'Aucune réponse du serveur AI';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(reason, style: GoogleFonts.poppins())),
        );
      }
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
        _status = 'idle';
      });
    }
  }

  // Toggle listening and auto-submit when final result received
  Future<void> _toggleListening() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) {
        setState(() {
          _listening = false;
          _status = 'stopped';
        });
      }
      _micScaleCtrl.reverse();
      return;
    }

    final granted = await _ensureMicPermission();
    if (!granted) {
      if (mounted) {
        setState(() => _status = 'Micro non autorisé');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Autorisez le micro pour utiliser la reconnaissance vocale', style: GoogleFonts.poppins())),
        );
      }
      return;
    }

    final available = await _speech.initialize(
      onStatus: (val) {
        if (mounted) setState(() => _status = val);
        if (val == 'done' || val == 'notListening') {
          if (mounted) setState(() => _listening = false);
          _micScaleCtrl.reverse();
        }
      },
      onError: (val) {
        if (mounted) {
          String userMsg = 'Erreur reconnaissance: ${val.errorMsg}';
          // Friendly mapping for common errors
          final msg = (val.errorMsg ?? '').toLowerCase();
          if (msg.contains('no_match') || msg.contains('nomatch') || msg.contains('no speech') || msg.contains('no_speech')) {
            userMsg = 'Aucune voix reconnue — réessayez en parlant plus fort ou plus près du micro.';
          } else if (msg.contains('speech_timeout') || msg.contains('timeout')) {
            userMsg = 'Temps écoulé — la reconnaissance n\'a détecté aucun son.';
          }

          setState(() {
            _status = 'error: ${val.errorMsg}';
            _listening = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(userMsg, style: GoogleFonts.poppins())),
          );
        }
        _micScaleCtrl.reverse();
      },
    );

    if (!available) {
      if (mounted) setState(() => _status = 'Non disponible (Micro refusé ou indisponible)');
      return;
    }

    if (mounted) {
      setState(() {
        _listening = true;
        _status = 'listening';
      });
    }
    _micScaleCtrl.repeat(reverse: true);

    _speech.listen(
      onResult: (result) {
        if (!mounted) return;
        // Only update the controller if the recognized words changed to avoid
        // repeated identical updates which can look like a duplication in UI.
        final recognized = result.recognizedWords;
        if (_controller.text != recognized) {
          setState(() {
            _controller.text = recognized;
            _controller.selection = TextSelection.fromPosition(TextPosition(offset: _controller.text.length));
          });
        }

        // If final result, stop listening and submit automatically
        try {
          if (result.finalResult) {
            // Only submit if we have recognized text
            final recognizedTrim = result.recognizedWords.trim();
            // stop listening UI/state (only stop if currently listening)
            try {
              _speech.stop();
            } catch (_) {}
            if (mounted) {
              setState(() {
                _listening = false;
                _status = 'stopped';
              });
            }
            _micScaleCtrl.reverse();
            if (recognizedTrim.isNotEmpty) {
              _submitAndAsk();
            } else {
              // Friendly message when nothing was captured
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Aucun texte reconnu — réessayez.', style: GoogleFonts.poppins())));
            }
          }
        } catch (e) {
          debugPrint('Error handling final result: $e');
        }
      },
      localeId: _selectedLanguage,
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
      cancelOnError: true,
      listenMode: stt.ListenMode.confirmation,
    );
  }

  @override
  void dispose() {
    _tts.stop();
    _speech.stop();
    _controller.dispose();
    _micScaleCtrl.dispose();
    super.dispose();
  }

  void _toggleFavorite() {
    final reply = _lastReply;
    if (reply == null) return;
    final exists = _favorites.contains(reply);
    setState(() {
      if (exists) {
        _favorites.remove(reply);
      } else {
        _favorites.insert(0, reply);
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(exists ? 'Retiré des favoris' : 'Ajouté aux favoris', style: GoogleFonts.poppins())),
    );
  }

  void _copyReply() {
    final reply = _lastReply;
    if (reply == null) return;
    Clipboard.setData(ClipboardData(text: reply));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copié dans le presse-papier', style: GoogleFonts.poppins())),
    );
  }

  void _removeHistoryAt(int index) {
    if (index < 0 || index >= _history.length) return;
    setState(() {
      _history.removeAt(index);
    });
  }

  void _onBottomNavTap(int idx) {
    setState(() => _selectedIndex = idx);
  }

  Widget _buildHome() {
    const serviceName = 'Service Vocal';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 40),
            CircleAvatar(
              radius: 52,
              backgroundColor: mint.withOpacity(0.12),
              backgroundImage: const AssetImage('assets/avatar.jpg'),
            ),
            const SizedBox(height: 18),
            Text(serviceName, style: GoogleFonts.poppins(fontSize: 22, fontWeight: FontWeight.w700, color: Colors.black87)),
            const SizedBox(height: 8),
            Text(
              'Entrez un texte ou utilisez la transcription vocale',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 13, color: Colors.grey[600]),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F8F8),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 12, offset: const Offset(0, 6))],
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 150),
                      child: TextField(
                        controller: _controller,
                        maxLines: 5,
                        style: GoogleFonts.poppins(fontSize: 15, color: Colors.black87),
                        decoration: InputDecoration(
                          hintText: 'Saisissez votre texte...',
                          hintStyle: GoogleFonts.poppins(color: Colors.grey[400]),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ScaleTransition(
                    scale: Tween<double>(begin: 1.0, end: 1.05).animate(CurvedAnimation(parent: _micScaleCtrl, curve: Curves.easeInOut)),
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _toggleListening,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _listening ? Colors.redAccent : mint,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                          padding: EdgeInsets.zero,
                        ),
                        child: Icon(_listening ? Icons.stop : Icons.mic, color: Colors.white, size: 26),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              switchInCurve: Curves.easeOutCubic,
              child: _lastReply == null
                  ? SizedBox(
                      key: const ValueKey('empty'),
                      width: double.infinity,
                      child: Text('Pas encore de réponse', textAlign: TextAlign.center, style: GoogleFonts.poppins(color: Colors.grey[500])),
                    )
                  : Container(
                      key: ValueKey(_lastReply),
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.grey[50],
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.withOpacity(0.12)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('Réponse AI', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 8),
                          Text(_lastReply ?? '', style: GoogleFonts.poppins(fontSize: 14)),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: <Widget>[
                              IconButton(onPressed: _copyReply, icon: const Icon(Icons.copy, size: 20), tooltip: 'Copier'),
                              IconButton(
                                onPressed: _toggleFavorite,
                                icon: Icon(
                                  (_lastReply != null && _favorites.contains(_lastReply)) ? Icons.favorite : Icons.favorite_border,
                                  color: (_lastReply != null && _favorites.contains(_lastReply)) ? Colors.redAccent : null,
                                ),
                                tooltip: 'Favoris',
                              ),
                              IconButton(onPressed: () => _speakText(_lastReply ?? ''), icon: const Icon(Icons.play_arrow, size: 20), tooltip: 'Écouter'),
                              IconButton(
                                onPressed: () async {
                                  try {
                                    await _tts.stop();
                                  } catch (_) {}
                                },
                                icon: const Icon(Icons.stop, size: 20),
                                tooltip: 'Arrêter la lecture',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            Text('Statut: $_status', style: GoogleFonts.poppins(color: Colors.grey[600], fontSize: 12)),
            const SizedBox(height: 14),
            Center(
              child: ElevatedButton(
                onPressed: _isLoading ? null : _submitAndAsk,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.black87,
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 36),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: _isLoading
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                          const SizedBox(width: 12),
                          Text('Envoi...', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600)),
                        ],
                      )
                    : Text('Transcription / Envoyer', style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildHistory() {
    if (_history.isEmpty) {
      return Center(child: Text('Aucun historique', style: GoogleFonts.poppins(color: Colors.grey[600])));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _history.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final item = _history[i];
        return Dismissible(
          key: ValueKey(item['time'] ?? i.toString()),
          direction: DismissDirection.endToStart,
          onDismissed: (_) => _removeHistoryAt(i),
          background: Container(
            color: Colors.redAccent,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            child: const Icon(Icons.delete, color: Colors.white),
          ),
          child: Card(
            elevation: 2,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            child: ListTile(
              title: Text(item['prompt'] ?? '', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
              subtitle: Text(item['reply'] ?? '', maxLines: 3, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                icon: const Icon(Icons.play_arrow),
                onPressed: () => _speakText(item['reply'] ?? ''),
              ),
              onTap: () {
                setState(() {
                  _controller.text = item['prompt'] ?? '';
                  _lastReply = item['reply'];
                  _selectedIndex = 0;
                });
              },
            ),
          ),
        );
      },
    );
  }

  Future<bool> _showUpdateProfileDialog() async {
    final nameCtrl = TextEditingController(text: _userFullName);
    final emailCtrl = TextEditingController(text: _userEmail);
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mettre à jour le profil', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                decoration: InputDecoration(labelText: 'Nom', border: const OutlineInputBorder()),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Entrez un nom' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: emailCtrl,
                decoration: InputDecoration(labelText: 'Email', border: const OutlineInputBorder()),
                validator: (v) => (v == null || !v.contains('@')) ? 'Entrez un email valide' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('Annuler', style: GoogleFonts.poppins())),
          ElevatedButton(
            onPressed: () async {
              if (!(formKey.currentState?.validate() ?? false)) return;
              try {
                await AuthService().updateProfile(name: nameCtrl.text.trim(), email: emailCtrl.text.trim());
                if (!mounted) return;
                setState(() {
                  _userFullName = nameCtrl.text.trim();
                  _userEmail = emailCtrl.text.trim();
                });
                Navigator.of(ctx).pop(true);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Profil mis à jour', style: GoogleFonts.poppins())));
              } on FirebaseAuthException catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Erreur')));
              } catch (_) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur inconnue')));
              }
            },
            child: Text('Enregistrer', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );

    nameCtrl.dispose();
    emailCtrl.dispose();
    return result == true;
  }

  Future<void> _confirmDeleteAccount() async {
    final pwdCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer le compte', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Entrez votre mot de passe pour confirmer la suppression', style: GoogleFonts.poppins()),
              const SizedBox(height: 8),
              TextFormField(
                controller: pwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Mot de passe'),
                validator: (v) => (v == null || v.isEmpty) ? 'Mot de passe requis' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('Annuler', style: GoogleFonts.poppins())),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              if (!(formKey.currentState?.validate() ?? false)) return;
              Navigator.of(ctx).pop(true);
            },
            child: Text('Supprimer', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await AuthService().deleteAccount(pwdCtrl.text);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Compte supprimé', style: GoogleFonts.poppins())));
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const Login()));
      } on FirebaseAuthException catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Erreur')));
      } catch (_) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur suppression')));
      }
    }
    pwdCtrl.dispose();
  }

  Future<bool> _showChangePasswordDialog() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Changer le mot de passe', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: currentCtrl,
                decoration: InputDecoration(labelText: 'Mot de passe actuel', border: const OutlineInputBorder()),
                obscureText: true,
                validator: (v) => (v == null || v.isEmpty) ? 'Entrez le mot de passe actuel' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: newCtrl,
                decoration: InputDecoration(labelText: 'Nouveau mot de passe', border: const OutlineInputBorder()),
                obscureText: true,
                validator: (v) => (v == null || v.length < 6) ? 'Au moins 6 caractères' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: confirmCtrl,
                decoration: InputDecoration(labelText: 'Confirmer le mot de passe', border: const OutlineInputBorder()),
                obscureText: true,
                validator: (v) => (v != newCtrl.text) ? 'Ne correspond pas' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text('Annuler', style: GoogleFonts.poppins())),
          ElevatedButton(
            onPressed: () async {
              if (!(formKey.currentState?.validate() ?? false)) return;
              try {
                await AuthService().changePassword(currentCtrl.text, newCtrl.text);
                if (!mounted) return;
                Navigator.of(ctx).pop(true);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Mot de passe mis à jour', style: GoogleFonts.poppins())));
              } on FirebaseAuthException catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Erreur')));
              } catch (_) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur inconnue')));
              }
            },
            child: Text('Modifier', style: GoogleFonts.poppins()),
          ),
        ],
      ),
    );

    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
    return changed == true;
  }

  Widget _buildSettings() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Paramètres', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 20),
          Text('Compte', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Card(
            elevation: 1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            child: ListTile(
              leading: _avatarUrl == null
                  ? CircleAvatar(child: Text(_userFullName.isNotEmpty ? _userFullName[0] : '?'))
                  : CircleAvatar(backgroundImage: NetworkImage(_avatarUrl!)),
              title: Text(_userFullName, style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
              subtitle: Text(_userEmail, style: GoogleFonts.poppins(color: Colors.grey[700])),
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _showUpdateProfileDialog,
            icon: const Icon(Icons.edit),
            label: Text('Mettre à jour le profil', style: GoogleFonts.poppins()),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: _showChangePasswordDialog,
            icon: const Icon(Icons.lock_outline),
            label: Text('Changer le mot de passe', style: GoogleFonts.poppins()),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _confirmDeleteAccount,
            icon: const Icon(Icons.delete, color: Colors.red),
            label: Text('Supprimer le compte', style: GoogleFonts.poppins()),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
          ),
          const SizedBox(height: 20),
          const SizedBox(height: 12),
          Text('Préférences', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          SwitchListTile(
            title: Text('Notifications', style: GoogleFonts.poppins()),
            value: _notificationsEnabled,
            onChanged: (v) => setState(() => _notificationsEnabled = v),
          ),
          SwitchListTile(
            title: Text('Synthèse vocale (TTS)', style: GoogleFonts.poppins()),
            value: _useTts,
            onChanged: (v) {
              setState(() => _useTts = v);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('TTS ${v ? 'activée' : 'désactivée'}', style: GoogleFonts.poppins())));
            },
          ),
          SwitchListTile(
            title: Text('Thème sombre (simulation)', style: GoogleFonts.poppins()),
            value: _isDarkTheme,
            onChanged: (v) {
              setState(() => _isDarkTheme = v);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Thème ${v ? 'sombre' : 'clair'} (simulation)', style: GoogleFonts.poppins())));
            },
          ),
          const SizedBox(height: 8),
          Text('Langue vocale', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _selectedLanguage,
            items: _languages.map((l) => DropdownMenuItem(value: l, child: Text(l))).toList(),
            onChanged: (v) {
              if (v == null) return;
              setState(() => _selectedLanguage = v);
              _initTts();
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Langue: $v', style: GoogleFonts.poppins())));
            },
            decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
          ),
          const SizedBox(height: 12),
          Text('Infos', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text('Modèle actuel: $_selectedModel', style: GoogleFonts.poppins(color: Colors.grey[700])),
        ],
      ),
    );
  }

  // New Models page
  Widget _buildModels() {
    Widget modelCard(String id, String title, String desc, IconData icon) {
      return Card(
        margin: const EdgeInsets.symmetric(vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            children: [
              CircleAvatar(backgroundColor: mint.withOpacity(0.14), child: Icon(icon, color: mint)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Text(desc, style: GoogleFonts.poppins(fontSize: 13, color: Colors.grey[700])),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ModelDetail(modelId: id, modelName: title))),
                          child: Text('Aperçu', style: GoogleFonts.poppins()),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            if (id == 'rag') {
                              Navigator.of(context).push(MaterialPageRoute(builder: (_) => RagPage()));
                              return;
                            }
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ouvrir $title', style: GoogleFonts.poppins())));
                          },
                          child: Text('Try', style: GoogleFonts.poppins()),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Models', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text('Aperçu des modèles disponibles', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            modelCard('rag', 'RAG (Retrieval-Augmented Generation)', 'Combine récupération de documents et génération pour réponses précises.', Icons.find_in_page),
            modelCard('veg_fruit', 'Veg/Fruit Classification', 'Classifie les images de fruits et légumes.', Icons.local_florist),
            modelCard('fashion', 'Fashion Classification', 'Détecte catégories textiles et styles de vêtements.', Icons.checkroom),
            modelCard('assistant', 'Assistant AI', 'Assistant conversant multi-tâches (Q&A, résumé, tâches).', Icons.smart_toy),
            const SizedBox(height: 20),
            Text('Modèle de génération actuel: $_selectedModel', style: GoogleFonts.poppins(color: Colors.grey[700])),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _buildHome(),
      _buildHistory(),
      _buildSettings(),
      _buildModels(),
    ];

    return Scaffold(
      backgroundColor: Colors.white,
      drawer: AppDrawer(
        fullName: _userFullName,
        email: _userEmail,
        avatarUrl: _avatarUrl,
        onNavigate: (route) {
          if (route == 'vocal_assistant') Navigator.pop(context);
        },
      ),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu, color: Colors.black87),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: Text('Service Vocal', style: GoogleFonts.poppins(color: Colors.black87, fontWeight: FontWeight.w600)),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        child: IndexedStack(index: _selectedIndex, children: pages),
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0.0, 0.05), end: Offset.zero).animate(anim),
            child: child,
          ),
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: _onBottomNavTap,
        items: const <BottomNavigationBarItem>[
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Accueil'),
          BottomNavigationBarItem(icon: Icon(Icons.history), label: 'Historique'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Paramètres'),
          BottomNavigationBarItem(icon: Icon(Icons.smart_toy), label: 'Models'),
        ],
        type: BottomNavigationBarType.fixed,
      ),
      floatingActionButton: _selectedIndex == 1 && _history.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () {
                setState(() {
                  _history.clear();
                });
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Historique vidé', style: GoogleFonts.poppins())));
              },
              label: Text('Vider', style: GoogleFonts.poppins()),
              icon: const Icon(Icons.delete_forever),
              backgroundColor: Colors.redAccent,
            )
          : null,
    );
  }
}