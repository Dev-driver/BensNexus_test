import 'package:bensnexus/client/client_operations_screen.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ClientsListScreen extends StatefulWidget {
  const ClientsListScreen({super.key});

  @override
  State<ClientsListScreen> createState() => _ClientsListScreenState();
}

class _ClientsListScreenState extends State<ClientsListScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _searchController = TextEditingController();

  List<String> _allClients = [];
  List<String> _filteredClients = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchClients();
    _searchController.addListener(_filterClients);
  }

  @override
  void dispose() {
    _searchController.removeListener(_filterClients);
    _searchController.dispose();
    super.dispose();
  }

  // Récupère tous les clients depuis la collection 'CLIENTS'.
  Future<void> _fetchClients() async {
    try {
      final snapshot = await _firestore.collection('CLIENTS').get();
      final clients = <String>{}; // Utilisation d'un Set pour garantir l'unicité
      for (var doc in snapshot.docs) {
        final data = doc.data();
        // Le nom du client se trouve dans le champ 'Nom_Client'
        final clientName = data['Nom_Client'] as String?;
        if (clientName != null && clientName.isNotEmpty) {
          clients.add(clientName);
        }
      }
      if (mounted) {
        setState(() {
          _allClients = clients.toList()..sort();
          _filteredClients = _allClients;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = "Erreur lors de la récupération des clients: $e";
          _isLoading = false;
        });
      }
    }
  }

  void _filterClients() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredClients = _allClients
          .where((client) => client.toLowerCase().contains(query))
          .toList();
    });
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(child: Text(_error!));
    }
    if (_allClients.isEmpty) {
      return const Center(child: Text('Aucun client trouvé.'));
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              labelText: 'Rechercher un client',
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8.0),
              ),
            ),
          ),
        ),
        Expanded(
          child: _filteredClients.isEmpty
              ? const Center(
                  child: Text('Aucun client correspondant à la recherche.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8.0, 0, 8.0, 8.0),
                  itemCount: _filteredClients.length,
                  itemBuilder: (context, index) {
                    final clientName = _filteredClients[index];
                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 4.0),
                      child: ListTile(
                        title: Text(clientName),
                        leading: const Icon(Icons.business,
                            color: Color.fromARGB(255, 169, 5, 5)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.of(context).push(MaterialPageRoute(
                            builder: (context) =>
                                ClientOperationsScreen(clientName: clientName),
                          ));
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Clients'),
        backgroundColor: const Color.fromARGB(255, 169, 5, 5),
      ),
      body: _buildBody(),
    );
  }
}
