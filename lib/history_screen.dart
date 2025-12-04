import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart'; // Pour le formatage de la date. Pensez à ajouter `intl: ^0.19.0` ou une version plus récente à votre pubspec.yaml

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text;
      });
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historique des Opérations'),
        backgroundColor: const Color.fromARGB(255, 169, 5, 5),
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                labelText: 'Rechercher (Réf, Chauffeur...)',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.0),
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                        },
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore.collection('historique').orderBy('date_archivage', descending: true).snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(child: Text('Erreur : ${snapshot.error}'));
                }
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(child: Text('Aucun historique trouvé.'));
                }

                var operations = snapshot.data!.docs;

                if (_searchQuery.isNotEmpty) {
                  final query = _searchQuery.toLowerCase();
                  operations = operations.where((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final driverName = (data['Driver'] as String? ?? '').toLowerCase();
                    final refLigne = (data['Ref_Ligne_Transport'] as String? ?? '').toLowerCase();
                    final tracteur = (data['Tracteur'] as String? ?? '').toLowerCase();

                    return driverName.contains(query) ||
                        refLigne.contains(query) ||
                        tracteur.contains(query);
                  }).toList();
                }

                if (operations.isEmpty) {
                  return const Center(child: Text('Aucun résultat pour cette recherche.'));
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8.0, 0, 8.0, 8.0),
                  itemCount: operations.length,
                  itemBuilder: (context, index) {
                    final doc = operations[index];
                    final data = doc.data() as Map<String, dynamic>;
                    final String driverName = data['Driver'] ?? 'N/A';
                    final String refLigne = data['Ref_Ligne_Transport'] ?? 'Référence non définie';
                    final Timestamp? archiveTimestamp = data['date_archivage'] as Timestamp?;
                    final String archiveDate = archiveTimestamp != null
                        ? DateFormat('dd/MM/yyyy HH:mm', 'fr_FR').format(archiveTimestamp.toDate())
                        : 'Date inconnue';

                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 6.0),
                      elevation: 2,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Colors.grey,
                          child: Icon(Icons.inventory_2, color: Colors.white),
                        ),
                        title: Text(refLigne, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('Chauffeur: $driverName\nArchivée le: $archiveDate'),
                        isThreeLine: true,
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}