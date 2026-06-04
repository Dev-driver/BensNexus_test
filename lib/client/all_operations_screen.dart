import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

enum SortOption {
  byReference,
  byDriver,
  byStatus,
  byDriverStatus,
}

class AllOperationsScreen extends StatefulWidget {
  const AllOperationsScreen({super.key});

  @override
  State<AllOperationsScreen> createState() => _AllOperationsScreenState();
}

class _AllOperationsScreenState extends State<AllOperationsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  SortOption _currentSortOption = SortOption.byReference;
  bool _isAscending = true;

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
        title: const Text('Toutes les Opérations'),
        backgroundColor: const Color.fromARGB(255, 169, 5, 5),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8.0, 8.0, 8.0, 0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      labelText: 'Rechercher (Réf, Chauffeur, Statut...)',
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
                IconButton(
                  icon: Icon(_isAscending ? Icons.arrow_downward : Icons.arrow_upward),
                  tooltip: 'Ordre de tri',
                  onPressed: () {
                    setState(() {
                      _isAscending = !_isAscending;
                    });
                  },
                ),
                PopupMenuButton<SortOption>(
                  icon: const Icon(Icons.sort),
                  tooltip: 'Trier par',
                  onSelected: (SortOption result) {
                    setState(() {
                      _currentSortOption = result;
                    });
                  },
                  itemBuilder: (BuildContext context) => <PopupMenuEntry<SortOption>>[
                    const PopupMenuItem<SortOption>(
                        value: SortOption.byReference, child: Text('Trier par Référence')),
                    const PopupMenuItem<SortOption>(
                        value: SortOption.byDriver, child: Text('Trier par Chauffeur')),
                    const PopupMenuItem<SortOption>(
                        value: SortOption.byStatus, child: Text('Trier par Statut du trajet')),
                    const PopupMenuItem<SortOption>(
                        value: SortOption.byDriverStatus, child: Text('Trier par Étape du chauffeur')),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore
                  .collection('ops_ligne_transport')
                  .limit(50)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(child: Text('Erreur : ${snapshot.error}'));
                }
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(child: Text('Aucune opération trouvée.'));
                }

                var operations = snapshot.data!.docs;

                // Appliquer le tri
                operations.sort((a, b) {
                  final dataA = a.data() as Map<String, dynamic>;
                  final dataB = b.data() as Map<String, dynamic>;
                  String valA, valB;

                  switch (_currentSortOption) {
                    case SortOption.byReference:
                      valA = dataA['Ref_Ligne_Transport'] as String? ?? '';
                      valB = dataB['Ref_Ligne_Transport'] as String? ?? '';
                      break;
                    case SortOption.byDriver:
                      valA = dataA['Driver'] as String? ?? '';
                      valB = dataB['Driver'] as String? ?? '';
                      break;
                    case SortOption.byStatus:
                      valA = dataA['Statut_Trajet'] as String? ?? '';
                      valB = dataB['Statut_Trajet'] as String? ?? '';
                      break;
                    case SortOption.byDriverStatus:
                      valA = dataA['statut_driver'] as String? ?? '';
                      valB = dataB['statut_driver'] as String? ?? '';
                      break;
                  }
                  return _isAscending ? valA.compareTo(valB) : valB.compareTo(valA);
                });

                if (_searchQuery.isNotEmpty) {
                  final query = _searchQuery.toLowerCase();
                  operations = operations.where((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final driverName = (data['Driver'] as String? ?? '').toLowerCase();
                    final refLigne = (data['Ref_Ligne_Transport'] as String? ?? '').toLowerCase();
                    final status = (data['Statut_Trajet'] as String? ?? '').toLowerCase();
                    final driverStatus = (data['statut_driver'] as String? ?? '').toLowerCase();

                    return driverName.contains(query) ||
                        refLigne.contains(query) ||
                        status.contains(query) ||
                        driverStatus.contains(query);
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
                    final String status = data['Statut_Trajet'] ?? 'Statut inconnu';
                    final String driverStatus = data['statut_driver'] ?? 'Non démarré';

                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 6.0),
                      elevation: 2,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: status == 'En cours' ? Colors.orange.shade700 : Colors.grey,
                          child: Icon(status == 'En cours' ? Icons.local_shipping : Icons.archive, color: Colors.white),
                        ),
                        title: Text(refLigne, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('Chauffeur: $driverName\nÉtape: $driverStatus'),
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
