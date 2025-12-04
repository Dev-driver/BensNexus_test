import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ProofViewerScreen extends StatefulWidget {
  final String operationDocId;
  final String? idLigneTransport;

  const ProofViewerScreen({
    super.key,
    required this.operationDocId,
    this.idLigneTransport,
  });

  @override
  State<ProofViewerScreen> createState() => _ProofViewerScreenState();
}

class _ProofViewerScreenState extends State<ProofViewerScreen> {
  late Future<Map<String, List<String>>> _uploadsFuture;

  @override
  void initState() {
    super.initState();
    _uploadsFuture = _fetchUploads();
  }

  Future<Map<String, List<String>>> _fetchUploads() async {
    final Map<String, List<String>> allUploads = {
      'Chargement': [],
      'Déchargement': [],
      'Restitution': [],
      'Documents': [],
    };

    try {
      // 1. Fetch from ops_ligne_transport
      final opDoc = await FirebaseFirestore.instance.collection('ops_ligne_transport').doc(widget.operationDocId).get();
      if (opDoc.exists) {
        final data = opDoc.data();
        if (data != null) {
          final chargementUrls = data['Upload_Chargement'] as List<dynamic>?;
          if (chargementUrls != null) {
            allUploads['Chargement'] = chargementUrls.map((url) => url.toString()).toList();
          }

          final dechargementUrls = data['Upload_Dechargement'] as List<dynamic>?;
          if (dechargementUrls != null) {
            allUploads['Déchargement'] = dechargementUrls.map((url) => url.toString()).toList();
          }
          
          final restitutionUrls = data['Upload_Restitution'] as List<dynamic>?;
          if (restitutionUrls != null) {
            allUploads['Restitution'] = restitutionUrls.map((url) => url.toString()).toList();
          }
        }
      }

      // 2. Fetch from docs_upload
      if (widget.idLigneTransport != null && widget.idLigneTransport!.isNotEmpty) {
        final docsQuery = await FirebaseFirestore.instance
            .collection('docs_upload')
            .where('ID_Ligne_Transport', isEqualTo: widget.idLigneTransport)
            .get();
        
        if (docsQuery.docs.isNotEmpty) {
          final docUrls = docsQuery.docs.map((doc) {
            return doc.data()['file_url'] as String?;
          }).whereType<String>().toList();
          allUploads['Documents'] = docUrls;
        }
      }
    } catch (e) {
      debugPrint("Error fetching uploads: $e");
      throw Exception("Erreur lors de la récupération des justificatifs.");
    }

    return allUploads;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Justificatifs & Documents'),
        backgroundColor: const Color.fromARGB(255, 169, 5, 5),
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<Map<String, List<String>>>(
        future: _uploadsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Erreur: ${snapshot.error}'));
          }
          
          final uploads = snapshot.data ?? {};
          final categories = ['Chargement', 'Déchargement', 'Restitution', 'Documents']
              .where((cat) => uploads.containsKey(cat) && uploads[cat]!.isNotEmpty)
              .toList();

          if (categories.isEmpty) {
             return const Center(child: Text('Aucun document trouvé pour cette opération.'));
          }

          return ListView.builder(
            itemCount: categories.length,
            itemBuilder: (context, index) {
              final category = categories[index];
              final urls = uploads[category]!;
              return _buildCategorySection(category, urls);
            },
          );
        },
      ),
    );
  }

  Widget _buildCategorySection(String title, List<String> urls) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(
            '$title (${urls.length})',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(
          height: 150,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: urls.length,
            itemBuilder: (context, index) {
              final url = urls[index];
              return Padding(
                padding: const EdgeInsets.all(4.0),
                child: GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => FullScreenImageViewer(imageUrl: url),
                    ));
                  },
                  child: Hero(
                    tag: url,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(
                        url,
                        width: 150,
                        height: 150,
                        fit: BoxFit.cover,
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;
                          return Container(
                            width: 150,
                            height: 150,
                            color: Colors.grey[300],
                            child: const Center(child: CircularProgressIndicator()),
                          );
                        },
                        errorBuilder: (context, error, stackTrace) {
                          return Container(
                            width: 150,
                            height: 150,
                            color: Colors.grey[300],
                            child: const Icon(Icons.broken_image, color: Colors.grey),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class FullScreenImageViewer extends StatelessWidget {
  final String imageUrl;
  const FullScreenImageViewer({super.key, required this.imageUrl});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Center(
        child: Hero(
          tag: imageUrl,
          child: InteractiveViewer(
            panEnabled: false,
            boundaryMargin: const EdgeInsets.all(20),
            minScale: 0.5,
            maxScale: 4,
            child: Image.network(imageUrl),
          ),
        ),
      ),
    );
  }
}