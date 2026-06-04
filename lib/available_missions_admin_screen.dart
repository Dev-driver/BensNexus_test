import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class AvailableMissionsAdminScreen extends StatefulWidget {
  const AvailableMissionsAdminScreen({super.key});

  @override
  State<AvailableMissionsAdminScreen> createState() =>
      _AvailableMissionsAdminScreenState();
}

class _AvailableMissionsAdminScreenState
    extends State<AvailableMissionsAdminScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> _toggleMissionStatus(DocumentSnapshot mission) async {
    final String currentStatus =
        (mission.data() as Map<String, dynamic>)['Statut'] ?? 'Close';
    final bool isCurrentlyOpen = currentStatus == 'Open';

    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isCurrentlyOpen
            ? 'Clôturer la mission ?'
            : 'Réouvrir la mission ?'),
        content: Text(isCurrentlyOpen
            ? 'Cette mission sera masquée pour les chauffeurs. Voulez-vous continuer ?'
            : 'Cette mission sera de nouveau visible par les chauffeurs.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
                backgroundColor: isCurrentlyOpen ? Colors.red : Colors.green),
            child: Text(isCurrentlyOpen ? 'Clôturer' : 'Réouvrir'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _firestore
            .collection('ops_mission_dispo')
            .doc(mission.id)
            .update({'Statut': isCurrentlyOpen ? 'Close' : 'Open'});
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('Mission ${isCurrentlyOpen ? "clôturée" : "réouverte"} avec succès.')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Erreur : $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gérer les Missions Disponibles'),
        backgroundColor: const Color(0xFFA90505),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _firestore.collection('ops_mission_dispo').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text("Erreur: ${snapshot.error}"));
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(
                child: Text("Aucune mission disponible pour le moment."));
          }

          final missions = snapshot.data!.docs;

          return ListView.builder(
            itemCount: missions.length,
            itemBuilder: (context, index) {
              final mission = missions[index];
              final data = mission.data() as Map<String, dynamic>;
              final String status = data['Statut'] ?? 'Close';
              final bool isOpen = status == 'Open';

              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                elevation: 3,
                color: isOpen ? Colors.white : Colors.grey.shade300,
                child: ListTile(
                  title: Text(data['Ref_Ligne_Transport'] ?? 'Mission sans référence'),
                  subtitle: Text(
                      '${data['Lieu_Chargement'] ?? 'N/A'} -> ${data['Lieu_Dechargement'] ?? 'N/A'}'),
                  trailing: ElevatedButton.icon(
                    onPressed: () => _toggleMissionStatus(mission),
                    icon: Icon(isOpen ? Icons.visibility_off : Icons.visibility),
                    label: Text(isOpen ? 'Clôturer' : 'Réouvrir'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isOpen ? Colors.red : Colors.green,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  isThreeLine: true,
                  onTap: () {
                    // On peut imaginer afficher plus de détails ici
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}