import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ClientOperationsScreen extends StatefulWidget {
  final String clientName;

  const ClientOperationsScreen({super.key, required this.clientName});

  @override
  State<ClientOperationsScreen> createState() => _ClientOperationsScreenState();
}

class _ClientOperationsScreenState extends State<ClientOperationsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Exécute la séquence de requêtes pour trouver les opérations d'un client.
  Future<List<QueryDocumentSnapshot>> _fetchClientOperations() async {
    // 1. Trouver l'ID_Client à partir du Nom_Client.
    final clientQuery = await _firestore
        .collection('CLIENTS')
        .where('Nom_Client', isEqualTo: widget.clientName)
        .limit(1)
        .get();

    if (clientQuery.docs.isEmpty) {
      return []; // Aucun client trouvé avec ce nom.
    }
    final String idClient = clientQuery.docs.first.get('ID_Client');

    // 2. Trouver tous les ID_Ops pour ce client dans la collection OPS.
    final opsQuery =
        await _firestore.collection('OPS').where('Client', isEqualTo: idClient).get();

    if (opsQuery.docs.isEmpty) {
      return []; // Aucune opération (OPS) trouvée pour ce client.
    }

    // Extraire tous les ID_Ops.
    final List<String> idOpsList = opsQuery.docs.map((doc) {
      // Conversion plus sûre pour éviter les erreurs si le champ est manquant ou d'un autre type.
      final data = doc.data();
      return data['ID_Ops'] as String?;
    }).whereType<String>().toList(); // Filtre les valeurs nulles pour ne garder que les chaînes valides.

    if (idOpsList.isEmpty) {
      return [];
    }

    // 3. Trouver les lignes de transport pour ces opérations.
    // Firestore limite les requêtes 'whereIn' à 30 éléments. Nous devons donc
    // diviser la liste des ID en lots (chunks) si elle est plus grande.
    final List<QueryDocumentSnapshot> allTransportLines = [];
    const chunkSize = 30;

    for (var i = 0; i < idOpsList.length; i += chunkSize) {
      final end = (i + chunkSize < idOpsList.length) ? i + chunkSize : idOpsList.length;
      final chunk = idOpsList.sublist(i, end);

      if (chunk.isNotEmpty) {
        final transportLinesQuery = await _firestore
            .collection('ops_ligne_transport')
            .where('ID_Ops', whereIn: chunk)
            .where('Statut_Trajet', isEqualTo: 'En cours')
            .get();
        allTransportLines.addAll(transportLinesQuery.docs);
      }
    }

    return allTransportLines;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.clientName, overflow: TextOverflow.ellipsis),
        backgroundColor: const Color.fromARGB(255, 169, 5, 5),
      ),
      body: FutureBuilder<List<QueryDocumentSnapshot>>(
        future: _fetchClientOperations(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Erreur de chargement : ${snapshot.error}'));
          }
          if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(16.0),
                child: Text(
                  'Aucune opération en cours pour ce client.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16),
                ),
              ),
            );
          }

          final operations = snapshot.data!;

          return ListView.builder(
            padding: const EdgeInsets.all(8.0),
            itemCount: operations.length,
            itemBuilder: (context, index) {
              final doc = operations[index];
              final data = doc.data() as Map<String, dynamic>;
              final String driverName = data['Driver'] ?? 'N/A';
              final String refLigne = data['Ref_Ligne_Transport'] ?? 'Référence non définie';
              final String driverStatus = data['statut_driver'] ?? 'Non démarré';

              return Card(
                margin: const EdgeInsets.symmetric(vertical: 6.0),
                elevation: 2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.orange,
                    child: Icon(Icons.local_shipping, color: Colors.white),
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
    );
  }
}
