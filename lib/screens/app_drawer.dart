import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppDrawer extends StatelessWidget {
  final String fullName;
  final String email;
  final String? avatarUrl;
  final void Function(String route)? onNavigate;

  const AppDrawer({
    super.key,
    required this.fullName,
    required this.email,
    this.avatarUrl,
    this.onNavigate,
  });

  void _nav(BuildContext context, String route) {
    Navigator.pop(context);
    if (onNavigate != null) onNavigate!(route);
  }

  @override
  Widget build(BuildContext context) {
    const mint = Color(0xFF00C78C);
    final initials = fullName.isNotEmpty
        ? fullName.trim().split(' ').where((s) => s.isNotEmpty).map((s) => s[0]).take(2).join()
        : 'U';

    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // header with avatar + name
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: mint.withOpacity(0.12),
                    backgroundImage: avatarUrl != null ? NetworkImage(avatarUrl!) : null,
                    child: avatarUrl == null
                        ? Text(
                            initials,
                            style: GoogleFonts.poppins(
                              color: mint,
                              fontWeight: FontWeight.w700,
                              fontSize: 18,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(fullName,
                            style: GoogleFonts.poppins(
                                fontSize: 16, fontWeight: FontWeight.w700, color: Colors.black87)),
                        const SizedBox(height: 4),
                        Text(email,
                            style: GoogleFonts.poppins(fontSize: 13, color: Colors.grey[600])),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.edit_outlined, color: Colors.grey[600]),
                    onPressed: () {
                      Navigator.pop(context);
                      if (onNavigate != null) onNavigate!('profile');
                    },
                  )
                ],
              ),
            ),
            const Divider(height: 1),
            // Menu title (optional)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Text('Menu', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
            // Image Classification (expandable)
            ExpansionTile(
              leading: const Icon(Icons.image_outlined, color: Colors.black54),
              title: Text('Image Classification Models', style: GoogleFonts.poppins(fontSize: 15)),
              subtitle: Text('Choose an image classification model',
                  style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey[600])),
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.only(left: 72, right: 16),
                  title: Text('CNN MODEL', style: GoogleFonts.poppins()),
                  onTap: () => _nav(context, 'image_mobilenet'),
                ),
                ListTile(
                  contentPadding: const EdgeInsets.only(left: 72, right: 16),
                  title: Text('ANN MODEL', style: GoogleFonts.poppins()),
                  onTap: () => _nav(context, 'image_efficientnet'),
                ),
                
                
              ],
            ),
            // Stock price prediction
            ListTile(
              leading: const Icon(Icons.trending_up, color: Colors.black54),
              title: Text('Stock price prediction', style: GoogleFonts.poppins(fontSize: 15)),
              onTap: () => _nav(context, 'stock_prediction'),
            ),
            // Vocal Assistant
            ListTile(
              leading: const Icon(Icons.mic_none, color: Colors.black54),
              title: Text('Vocal Assistant', style: GoogleFonts.poppins(fontSize: 15)),
              onTap: () => _nav(context, 'vocal_assistant'),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text('v1.0.0', style: GoogleFonts.poppins(color: Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }
}