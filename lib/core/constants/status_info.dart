import 'package:flutter/material.dart';

class StatusInfo {
  const StatusInfo({required this.label, required this.icon, required this.color});
  final String label;
  final IconData icon;
  final Color color;
}

const List<StatusInfo> kDriverStatuses = [
  StatusInfo(label: 'En Chargement', icon: Icons.unarchive_outlined, color: Colors.red),
  StatusInfo(label: 'En route', icon: Icons.local_shipping, color: Colors.orange),
  StatusInfo(label: 'Arrivé sur site', icon: Icons.location_on, color: Colors.blue),
  StatusInfo(label: 'Déchargement terminé', icon: Icons.archive_outlined, color: Colors.green),
];

const List<StatusInfo> kReturnStatuses = [
  StatusInfo(label: 'En retour', icon: Icons.u_turn_left, color: Colors.purple),
  StatusInfo(label: 'Arrivé en restitution', icon: Icons.local_parking, color: Colors.teal),
];
