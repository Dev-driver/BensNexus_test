import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

/// Envoie une notification de changement de statut au serveur backend.
///
/// [idLigneTransport] est l'ID de la ligne de transport (ex: "0b597384").
/// [newStatus] est le nouveau statut du trajet (ex: "Validée").
/// [driverName] est le nom du chauffeur.
/// [clientName] est le nom du client.
Future<void> sendStatusNotification({
  required String idLigneTransport,
  required String newStatus,
  String? driverName,
  String? clientName,
}) async {
  const String serverUrl = 'https://bens-groupe.com/api/notification/statut';
  // Token fourni via --dart-define=NOTIFICATION_API_TOKEN=<secret> au moment du build.
  const String token = String.fromEnvironment('NOTIFICATION_API_TOKEN');

  try {
    final response = await http.post(
      Uri.parse(serverUrl),
      headers: {
        'Content-Type': 'application/json; charset=UTF-8',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'ID_Ligne_Transport': idLigneTransport,
        'nouveau_statut': newStatus,
        'driver_name': driverName ?? 'Non spécifié',
        'client_name': clientName ?? 'Non spécifié',
      }),
    );

    if (response.statusCode == 200) {
      // La requête a réussi.
      final responseBody = jsonDecode(response.body);
      debugPrint('Succès de la notification: ${responseBody['message']}');
    } else {
      // Le serveur a répondu avec un code d'erreur (4xx, 5xx).
      final responseBody = jsonDecode(response.body);
      debugPrint('Erreur de notification du serveur (${response.statusCode}): ${responseBody['error']}');
    }
  } catch (e) {
    // Une erreur réseau ou autre est survenue.
    debugPrint('Erreur lors de l\'envoi de la requête de notification: $e');
  }
}
