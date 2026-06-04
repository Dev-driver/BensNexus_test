import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:bensnexus/core/constants/app_colors.dart';

class AvailableMissionsList extends StatelessWidget {
  const AvailableMissionsList({
    super.key,
    required this.stream,
    required this.isSubmitting,
    required this.onAccept,
  });

  final Stream<QuerySnapshot>? stream;
  final bool isSubmitting;
  final void Function(DocumentSnapshot mission) onAccept;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text("Erreur: ${snapshot.error}"));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const Center(child: Text("Aucune mission disponible pour le moment."));
        }

        final missions = snapshot.data!.docs;

        return ListView.builder(
          itemCount: missions.length,
          itemBuilder: (context, index) {
            final mission = missions[index];
            final data = mission.data() as Map<String, dynamic>;

            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, color: AppColors.primary, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            data['Lieu_Chargement'] ?? 'N/A',
                            textAlign: TextAlign.start,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8.0),
                          child: Icon(Icons.arrow_forward, color: Colors.grey, size: 18),
                        ),
                        Expanded(
                          child: Text(
                            data['Lieu_Dechargement'] ?? 'N/A',
                            textAlign: TextAlign.end,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (data['Date_Mission'] != null) ...[
                      Row(
                        children: [
                          const Icon(Icons.calendar_today_outlined, color: Colors.grey, size: 18),
                          const SizedBox(width: 8),
                          Text(data['Date_Mission'].toString()),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        const Icon(Icons.info_outline, color: Colors.grey, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${data['Nature_Produits'] ?? 'N/A'} • ${data['Nature_Transport'] ?? 'N/A'} • ${data['Poids'] ?? '-'} kg',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ElevatedButton(
                          onPressed: isSubmitting ? null : () => onAccept(mission),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green.shade700,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text("M'intéresse"),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
