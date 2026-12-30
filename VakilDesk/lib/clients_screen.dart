import 'package:material_ui/material_ui.dart';

import 'add_client_screen.dart';
import 'database_helper.dart';
import 'client_details_screen.dart';

class ClientsScreen extends StatefulWidget {
  const ClientsScreen({super.key});

  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  List<Map<String, dynamic>> _clients = [];
  bool _loadFailed = false;
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadClients();
  }

  Future<void> _loadClients() async {
    try {
      final clients = await DatabaseHelper.instance.getClients();

      if (!mounted) return;

      setState(() {
        _clients = clients;
        _loadFailed = false;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _loadFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredClients = _clients.where((client) {
      final name = (client['name'] ?? '').toString().toLowerCase();
      final phone = (client['phone'] ?? '').toString();
      final query = _searchQuery.trim().toLowerCase();

      return name.contains(query) || phone.contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Clients'),
        backgroundColor: const Color(0xFF173B63),
        foregroundColor: Colors.white,

        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(76),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (value) {
                setState(() {
                  _searchQuery = value;
                });
              },
              decoration: InputDecoration(
                hintText: 'Search by name or mobile number',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ),
      ),

      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
          ? Center(
              child: FilledButton(
                onPressed: _loadClients,
                child: const Text('Unable to load clients. Retry'),
              ),
            )
          : filteredClients.isEmpty
          ? Center(
              child: Text(
                _searchQuery.trim().isEmpty
                    ? 'No clients added yet'
                    : 'No matching clients found',
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: filteredClients.length,
              itemBuilder: (context, index) {
                final client = filteredClients[index];

                return Card(
                  child: ListTile(
                    onTap: () async {
                      final updated = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (context) =>
                              ClientDetailsScreen(clientData: client),
                        ),
                      );

                      if (!mounted) return;

                      if (updated == true) {
                        await _loadClients();
                      }
                    },

                    leading: const CircleAvatar(child: Icon(Icons.person)),
                    title: Text(client['name'] ?? ''),
                    subtitle: Text(client['phone'] ?? ''),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                );
              },
            ),

      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final result = await Navigator.push<Map<String, String>>(
            context,
            MaterialPageRoute(builder: (context) => const AddClientScreen()),
          );

          if (result != null) {
            try {
              await DatabaseHelper.instance.insertClient(result);
              await _loadClients();
              if (!context.mounted) return;

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Client saved successfully')),
              );
            } catch (e) {
              if (!context.mounted) return;

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Unable to save client')),
              );
            }
          }
        },

        icon: const Icon(Icons.person_add),
        label: const Text('Add Client'),
      ),
    );
  }
}
