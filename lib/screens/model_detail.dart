import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class ModelDetail extends StatelessWidget {
  final String modelId;
  final String modelName;

  const ModelDetail({super.key, required this.modelId, required this.modelName});

  @override
  Widget build(BuildContext context) {
    String desc = '';
    Widget preview = const SizedBox.shrink();

    switch (modelId) {
      case 'rag':
        desc = 'RAG (Retrieval-Augmented Generation) combine la récupération documentaire et la génération de texte pour fournir des réponses précises et fondées.';
        preview = Padding(
          padding: const EdgeInsets.only(top: 12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Exemple d\'usage:', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text('''Q: "Quelle est la procédure pour... ?"
R: RAG récupère des documents pertinents puis synthétise la réponse.''', style: GoogleFonts.poppins()),
            ],
          ),
        );
        break;
      case 'veg_fruit':
        desc = 'Modèle de classification d\'images pour fruits et légumes. Idéal pour applications de reconnaissance alimentaire et inventaire.';
        preview = Padding(
          padding: const EdgeInsets.only(top: 12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Aperçu visuel:', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Container(
                height: 140,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.grey[200]),
                child: const Center(child: Icon(Icons.image, size: 48, color: Colors.grey)),
              ),
              const SizedBox(height: 8),
              Text('Appuyez sur "Classify" pour tester localement (placeholder).', style: GoogleFonts.poppins()),
              const SizedBox(height: 8),
              ElevatedButton(onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Classification demo (placeholder)'))), child: Text('Classify')),
            ],
          ),
        );
        break;
      case 'fashion':
        desc = 'Classification mode: reconnaît catégories, couleurs, et styles. Utile pour e-commerce et tagging automatique.';
        preview = Padding(
          padding: const EdgeInsets.only(top: 12.0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Exemple:', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text('Image -> Category: "T-shirt" | Color: "Blue" | Style: "Casual"', style: GoogleFonts.poppins()),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Fashion demo (placeholder)'))), child: Text('Tester')),
          ]),
        );
        break;
      case 'assistant':
      default:
        desc = 'Assistant AI: assistant conversationnel multi-tâches pour Q&A, résumé, génération de texte, et automations simples.';
        preview = Padding(
          padding: const EdgeInsets.only(top: 12.0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Exemple de prompt:', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text('"Rédige un court résumé des points clés de ce document"', style: GoogleFonts.poppins()),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Assistant demo (placeholder)'))), child: Text('Interroger')),
          ]),
        );
        break;
    }

    return Scaffold(
      appBar: AppBar(title: Text(modelName)),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(modelName, style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(desc, style: GoogleFonts.poppins()),
          preview,
          const Spacer(),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => Navigator.of(context).pop(), child: Text('Fermer')),
          ),
        ]),
      ),
    );
  }
}
