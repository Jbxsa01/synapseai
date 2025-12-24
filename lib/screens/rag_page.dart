import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class RagPage extends StatefulWidget {
  const RagPage({super.key});

  @override
  State<RagPage> createState() => _RagPageState();
}

class _RagPageState extends State<RagPage> {
  String? _fileName;
  String _documentText = '';
  bool _loading = false;
  final List<Map<String, String>> _messages = [];
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _questionCtrl = TextEditingController();
  static const Color _mint = Color(0xFF00C78C);

  @override
  void dispose() {
    _scrollController.dispose();
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    setState(() => _loading = true);
    try {
      final result = await FilePicker.platform.pickFiles(withData: true);
      if (result == null) return;
      final file = result.files.first;
      setState(() => _fileName = file.name);

      final lower = (file.name ?? '').toLowerCase();
      if (lower.endsWith('.pdf') || lower.endsWith('.pptx')) {
        final extracted = await _uploadFileToServer(file);
        setState(() => _documentText = extracted ?? '');
      } else {
        String text = '';
        if (kIsWeb) {
          if (file.bytes != null) text = utf8.decode(file.bytes!);
        } else {
          if (file.path != null) {
            text = await File(file.path!).readAsString();
          } else if (file.bytes != null) {
            text = utf8.decode(file.bytes!);
          }
        }
        setState(() => _documentText = text);
      }
    } catch (e) {
      setState(() => _documentText = '');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<String?> _uploadFileToServer(PlatformFile file) async {
    final envUrl = dotenv.env['SERVER_URL'];
    String base;
    if (envUrl != null && envUrl.isNotEmpty) {
      base = envUrl;
    } else {
      if (!kIsWeb && Platform.isAndroid) {
        base = 'http://10.0.2.2:5000';
      } else {
        base = 'http://127.0.0.1:5000';
      }
    }
    final uri = Uri.parse('$base/upload');

    final request = http.MultipartRequest('POST', uri);
    if (file.path != null) {
      request.files.add(await http.MultipartFile.fromPath('file', file.path!));
    } else if (file.bytes != null) {
      request.files.add(http.MultipartFile.fromBytes('file', file.bytes!, filename: file.name));
    } else {
      throw Exception('No file data');
    }

    final streamed = await request.send().timeout(const Duration(seconds: 60));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final map = jsonDecode(res.body) as Map<String, dynamic>;
      return map['text'] as String? ?? '';
    }
    throw Exception('Upload failed ${res.statusCode} ${res.body}');
  }

  List<String> _chunkText(String text, {int chunkSize = 800}) {
    final words = text.split(RegExp('\\s+'));
    final chunks = <String>[];
    for (var i = 0; i < words.length; i += chunkSize) {
      final end = (i + chunkSize < words.length) ? i + chunkSize : words.length;
      chunks.add(words.sublist(i, end).join(' '));
    }
    return chunks;
  }

  int _score(String chunk, String query) {
    final cTokens = chunk.toLowerCase().split(RegExp('[^a-z0-9]+'))..removeWhere((s) => s.isEmpty);
    final qTokens = query.toLowerCase().split(RegExp('[^a-z0-9]+'))..removeWhere((s) => s.isEmpty);
    final setC = cTokens.toSet();
    var count = 0;
    for (var t in qTokens) if (setC.contains(t)) count++;
    return count;
  }

  Future<void> _askQuestion(String question) async {
    if (question.trim().isEmpty) return;
    setState(() {
      _loading = true;
      _messages.add({'role': 'user', 'text': question, 'time': DateTime.now().toIso8601String()});
    });

    final chunks = _chunkText(_documentText);
    final scored = <Map<String, dynamic>>[];
    for (var c in chunks) {
      scored.add({'text': c, 'score': _score(c, question)});
    }
    scored.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
    final top = scored.where((s) => (s['score'] as int) > 0).take(3).map((s) => s['text'] as String).toList();
    if (top.isEmpty && chunks.isNotEmpty) top.add(chunks.first);

    final promptBuffer = StringBuffer();
    promptBuffer.writeln('You are an assistant that answers using only the provided document excerpts.');
    promptBuffer.writeln('Document excerpts:');
    for (var i = 0; i < top.length; i++) {
      promptBuffer.writeln('Excerpt ${i + 1}:');
      promptBuffer.writeln(top[i]);
      promptBuffer.writeln();
    }
    promptBuffer.writeln('Question: $question');
    promptBuffer.writeln('Answer:');

    String resultText = '';
    try {
      resultText = await _callLocalServer(promptBuffer.toString());
    } catch (e) {
      final excerpt = top.isNotEmpty ? top.first : '';
      resultText = 'Réponse locale (fallback)\\n\\nContexte:\n${excerpt.substring(0, excerpt.length > 800 ? 800 : excerpt.length)}';
      if (mounted) {
        final msg = e?.toString() ?? 'Erreur serveur local inconnue';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Impossible de contacter le serveur local: $msg', style: GoogleFonts.poppins())));
      }
    }

    setState(() {
      _messages.add({'role': 'assistant', 'text': _formatMessageText(resultText), 'time': DateTime.now().toIso8601String()});
      _loading = false;
    });

    await Future.delayed(const Duration(milliseconds: 50));
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  String _formatMessageText(String? raw) {
    if (raw == null) return '';
    var s = raw;
    s = s.replaceAll(RegExp(r"\\\\r\\\\n|\\\\n|\\\\r"), '\\n');
    s = s.replaceAll(RegExp(r"\\r\\n|\\n|\\r"), '\\n');
    s = s.replaceAll(RegExp(r"\\+"), '');
    s = s.replaceAll('**', '');
    s = s.replaceAll('__', '');
    s = s.replaceAll(RegExp(r'\\n{3,}'), '\\n\\n');
    return s.trim();
  }

  String _formatTime(String? iso) {
    if (iso == null) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '$h:$m';
    } catch (e) {
      return '';
    }
  }

  Future<String> _callLocalServer(String prompt) async {
    final envUrl = dotenv.env['SERVER_URL'];
    String base;
    if (envUrl != null && envUrl.isNotEmpty) {
      base = envUrl;
    } else {
      if (!kIsWeb && Platform.isAndroid) {
        base = 'http://10.0.2.2:5000';
      } else {
        base = 'http://127.0.0.1:5000';
      }
    }
    final uri = Uri.parse('$base/generate');
    final body = jsonEncode({'prompt': prompt});
    try {
      final res = await http.post(uri, headers: {'Content-Type': 'application/json'}, body: body).timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final map = jsonDecode(res.body) as Map<String, dynamic>;
        return map['text'] as String? ?? map['output'] as String? ?? '';
      }
      throw Exception('Local server error ${res.statusCode}: ${res.body} (url: $base)');
    } catch (e) {
      throw Exception('Local HTTP error (${base}): $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('RAG - Document Q&A')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Row(children: [
              ElevatedButton.icon(onPressed: _pickFile, icon: const Icon(Icons.upload_file), label: const Text('Upload file')),
              const SizedBox(width: 12),
              if (_fileName != null) Expanded(child: Text(_fileName!, style: GoogleFonts.poppins())),
            ]),
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: const LinearGradient(colors: [Colors.white, Color(0xFFF7FBF9)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
                ),
                child: _messages.isEmpty
                    ? Center(child: Text('Posez une question pour obtenir une réponse basée sur le document.', style: GoogleFonts.poppins(color: Colors.grey)))
                    : ListView.separated(
                        controller: _scrollController,
                        itemCount: _messages.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, i) {
                          final m = _messages[i];
                          final isUser = m['role'] == 'user';
                          final bubbleColor = isUser ? _mint : Colors.grey[100];
                          final textColor = isUser ? Colors.white : Colors.black87;
                          final align = isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start;

                          return Row(
                            mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!isUser) ...[
                                CircleAvatar(radius: 18, backgroundColor: Colors.grey[300], child: Text('AI', style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 12))),
                                const SizedBox(width: 10),
                              ],
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: align,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                                      decoration: BoxDecoration(
                                        color: bubbleColor,
                                        borderRadius: BorderRadius.only(
                                          topLeft: const Radius.circular(18),
                                          topRight: const Radius.circular(18),
                                          bottomLeft: Radius.circular(isUser ? 18 : 4),
                                          bottomRight: Radius.circular(isUser ? 4 : 18),
                                        ),
                                        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))],
                                      ),
                                      child: Text(m['text'] ?? '', style: GoogleFonts.poppins(color: textColor, fontSize: 15)),
                                    ),
                                    const SizedBox(height: 6),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      child: Text(_formatTime(m['time']), style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey)),
                                    ),
                                  ],
                                ),
                              ),
                              if (isUser) ...[
                                const SizedBox(width: 10),
                                CircleAvatar(radius: 18, backgroundColor: _mint, child: const Icon(Icons.person, color: Colors.white, size: 16)),
                              ],
                            ],
                          );
                        },
                      ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _questionCtrl,
              decoration: InputDecoration(hintText: 'Posez une question au document', border: const OutlineInputBorder()),
              minLines: 1,
              maxLines: 3,
            ),
            const SizedBox(height: 8),
            Row(children: [
              ElevatedButton(
                onPressed: _loading ? null : () => _askQuestion(_questionCtrl.text),
                child: _loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator()) : const Text('Interroger'),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _documentText = '';
                    _fileName = null;
                    _messages.clear();
                    _questionCtrl.clear();
                  });
                },
                style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                child: const Text('Clear'),
              ),
            ]),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
        
