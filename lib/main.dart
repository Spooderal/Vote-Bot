
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/inventory_screen.dart';

void main() {
  runApp(const KitchenInventoryApp());
}

class KitchenInventoryApp extends StatelessWidget {
  const KitchenInventoryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Kitchen Inventory',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF52796F),
        ),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class KitchenSection {
  String name;
  IconData icon;

  KitchenSection(this.name, this.icon);

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'icon': icon.codePoint,
      'fontFamily': icon.fontFamily,
      'fontPackage': icon.fontPackage,
    };
  }

  factory KitchenSection.fromJson(Map<String, dynamic> json) {
    return KitchenSection(
      json['name'] as String,
      IconData(
        json['icon'] as int,
        fontFamily: json['fontFamily'] as String?,
        fontPackage: json['fontPackage'] as String?,
      ),
    );
  }
}

class ExpiryEntry {
  final String itemName;
  final String sectionName;
  final DateTime date;
  final bool isUseBy;

  ExpiryEntry({
    required this.itemName,
    required this.sectionName,
    required this.date,
    required this.isUseBy,
  });

  int get daysRemaining {
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    final expiryOnly = DateTime(date.year, date.month, date.day);

    return expiryOnly.difference(todayOnly).inDays;
  }
}

class InventorySearchEntry {
  final String itemName;
  final String sectionName;
  final DateTime? bestBefore;
  final DateTime? useBy;
  final bool inStock;

  InventorySearchEntry({
    required this.itemName,
    required this.sectionName,
    required this.bestBefore,
    required this.useBy,
    required this.inStock,
  });

  List<DateTime> get expiryDates {
    return [
      if (bestBefore != null) bestBefore!,
      if (useBy != null) useBy!,
    ];
  }

  int? get earliestDaysRemaining {
    if (expiryDates.isEmpty) return null;

    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);

    final differences = expiryDates.map((date) {
      final expiryOnly = DateTime(date.year, date.month, date.day);
      return expiryOnly.difference(todayOnly).inDays;
    }).toList();

    differences.sort();
    return differences.first;
  }

  bool get isExpired {
    return inStock &&
        expiryDates.any((date) {
          final today = DateTime.now();
          final todayOnly = DateTime(today.year, today.month, today.day);
          final expiryOnly = DateTime(date.year, date.month, date.day);
          return expiryOnly.isBefore(todayOnly);
        });
  }

  bool get isExpiringSoon {
    final days = earliestDaysRemaining;
    return inStock && days != null && days >= 0 && days <= 7;
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const String storageKey = 'kitchen_sections';

  List<KitchenSection> sections = [];
  List<ExpiryEntry> expiryEntries = [];
  List<InventorySearchEntry> allInventoryItems = [];

  final TextEditingController searchController = TextEditingController();

  String searchQuery = '';
  String selectedFilter = 'All items';
  String selectedSort = 'Name A-Z';

  bool isLoading = true;
  bool isLoadingExpiry = true;

  final List<KitchenSection> defaultSections = [
    KitchenSection('Fridge 1', Icons.kitchen),
    KitchenSection('Fridge 2', Icons.kitchen),
    KitchenSection('Freezer 1', Icons.ac_unit),
    KitchenSection('Freezer 2', Icons.ac_unit),
    KitchenSection('Big Freezer', Icons.ac_unit),
    KitchenSection('Pantry', Icons.inventory_2),
    KitchenSection('Baking Cupboard', Icons.bakery_dining),
    KitchenSection('Herbs and Spices Cupboard', Icons.spa),
  ];

  @override
  void initState() {
    super.initState();
    loadSections();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> loadSections() async {
    final prefs = await SharedPreferences.getInstance();
    final savedData = prefs.getString(storageKey);

    if (savedData == null) {
      sections = List.from(defaultSections);
      await saveSections();
    } else {
      final List<dynamic> decoded = jsonDecode(savedData);

      sections = decoded.map((section) {
        return KitchenSection.fromJson(
          Map<String, dynamic>.from(section),
        );
      }).toList();
    }

    if (!mounted) return;

    setState(() {
      isLoading = false;
    });

    await loadInventoryData();
  }

  Future<void> saveSections() async {
    final prefs = await SharedPreferences.getInstance();

    final data = sections.map((section) {
      return section.toJson();
    }).toList();

    await prefs.setString(storageKey, jsonEncode(data));
  }

  Future<void> loadInventoryData() async {
    if (!mounted) return;

    setState(() {
      isLoadingExpiry = true;
    });

    final prefs = await SharedPreferences.getInstance();

    final List<ExpiryEntry> loadedExpiry = [];
    final List<InventorySearchEntry> loadedItems = [];

    for (final section in sections) {
      final key =
          'inventory_${Uri.encodeComponent(section.name)}';

      final savedData = prefs.getString(key);

      if (savedData == null) continue;

      try {
        final List<dynamic> decoded = jsonDecode(savedData);

        for (final data in decoded) {
          final item = Map<String, dynamic>.from(data);

          final String name = item['name'] ?? '';
          final bool inStock = item['inStock'] ?? true;

          final DateTime? bestBefore =
              item['bestBefore'] == null
                  ? null
                  : DateTime.parse(item['bestBefore']);

          final DateTime? useBy =
              item['useBy'] == null
                  ? null
                  : DateTime.parse(item['useBy']);

          loadedItems.add(
            InventorySearchEntry(
              itemName: name,
              sectionName: section.name,
              bestBefore: bestBefore,
              useBy: useBy,
              inStock: inStock,
            ),
          );

          if (!inStock) continue;

          if (bestBefore != null) {
            loadedExpiry.add(
              ExpiryEntry(
                itemName: name,
                sectionName: section.name,
                date: bestBefore,
                isUseBy: false,
              ),
            );
          }

          if (useBy != null) {
            loadedExpiry.add(
              ExpiryEntry(
                itemName: name,
                sectionName: section.name,
                date: useBy,
                isUseBy: true,
              ),
            );
          }
        }
      } catch (e) {
        debugPrint('Could not load data for ${section.name}: $e');
      }
    }

    loadedExpiry.sort((a, b) {
      return a.daysRemaining.compareTo(b.daysRemaining);
    });

    loadedItems.sort((a, b) {
      return a.itemName.toLowerCase().compareTo(
            b.itemName.toLowerCase(),
          );
    });

    if (!mounted) return;

    setState(() {
      expiryEntries = loadedExpiry;
      allInventoryItems = loadedItems;
      isLoadingExpiry = false;
    });
  }

  List<InventorySearchEntry> get filteredItems {
    List<InventorySearchEntry> results =
        List.from(allInventoryItems);

    // Apply the text search.
    if (searchQuery.trim().isNotEmpty) {
      results = results.where((item) {
        return item.itemName
            .toLowerCase()
            .contains(searchQuery.trim().toLowerCase());
      }).toList();
    }

    // Apply the selected filter.
    switch (selectedFilter) {
      case 'Expired':
        results = results.where((item) => item.isExpired).toList();
        break;

      case 'Expiring soon':
        results =
            results.where((item) => item.isExpiringSoon).toList();
        break;

      case 'Out of stock':
        results = results.where((item) => !item.inStock).toList();
        break;

      case 'In stock':
        results = results.where((item) => item.inStock).toList();
        break;

      case 'All items':
        break;
    }

    // Apply the selected sorting order.
    if (selectedSort == 'Name A-Z') {
      results.sort((a, b) {
        return a.itemName.toLowerCase().compareTo(
              b.itemName.toLowerCase(),
            );
      });
    } else if (selectedSort == 'Name Z-A') {
      results.sort((a, b) {
        return b.itemName.toLowerCase().compareTo(
              a.itemName.toLowerCase(),
            );
      });
    } else if (selectedSort == 'Earliest expiry') {
      results.sort((a, b) {
        final aDate =
            a.earliestDaysRemaining ?? 999999;
        final bDate =
            b.earliestDaysRemaining ?? 999999;
        return aDate.compareTo(bDate);
      });
    } else if (selectedSort == 'Latest expiry') {
      results.sort((a, b) {
        final aDate =
            a.earliestDaysRemaining ?? -999999;
        final bDate =
            b.earliestDaysRemaining ?? -999999;
        return bDate.compareTo(aDate);
      });
    }

    return results;
  }

  int get expiredCount =>
      expiryEntries.where((e) => e.daysRemaining < 0).length;

  int get threeDayCount => expiryEntries
      .where((e) => e.daysRemaining >= 0 && e.daysRemaining <= 3)
      .length;

  int get sevenDayCount => expiryEntries
      .where((e) => e.daysRemaining >= 4 && e.daysRemaining <= 7)
      .length;

  String formatDate(DateTime? date) {
    if (date == null) return 'Not set';

    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  void addSection() {
    final controller = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add kitchen section'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Section name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final name = controller.text.trim();

              if (name.isNotEmpty) {
                setState(() {
                  sections.add(
                    KitchenSection(name, Icons.inventory_2),
                  );
                });

                await saveSections();
                await loadInventoryData();
              }

              if (dialogContext.mounted) {
                Navigator.pop(dialogContext);
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ).then((_) {
      controller.dispose();
    });
  }

  void renameSection(KitchenSection section) {
    final controller = TextEditingController(text: section.name);

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename section'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Section name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final newName = controller.text.trim();

              if (newName.isEmpty) return;

              final oldName = section.name;

              setState(() {
                section.name = newName;
              });

              await saveSections();

              final prefs = await SharedPreferences.getInstance();

              final oldKey =
                  'inventory_${Uri.encodeComponent(oldName)}';

              final newKey =
                  'inventory_${Uri.encodeComponent(newName)}';

              final savedItems = prefs.getString(oldKey);

              if (savedItems != null) {
                await prefs.setString(newKey, savedItems);
                await prefs.remove(oldKey);
              }

              await loadInventoryData();

              if (dialogContext.mounted) {
                Navigator.pop(dialogContext);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ).then((_) {
      controller.dispose();
    });
  }

  void deleteSection(KitchenSection section) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete section?'),
        content: Text(
          'Are you sure you want to delete "${section.name}"? '
          'All items stored in this section will also be deleted. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
            ),
            onPressed: () async {
              setState(() {
                sections.remove(section);
              });

              await saveSections();

              final prefs = await SharedPreferences.getInstance();

              final key =
                  'inventory_${Uri.encodeComponent(section.name)}';

              await prefs.remove(key);

              await loadInventoryData();

              if (dialogContext.mounted) {
                Navigator.pop(dialogContext);
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void showSectionMenu(KitchenSection section, String action) {
    if (action == 'rename') {
      renameSection(section);
    } else if (action == 'delete') {
      deleteSection(section);
    }
  }

  void openSection(String sectionName) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => InventoryScreen(
          sectionName: sectionName,
        ),
      ),
    ).then((_) {
      loadInventoryData();
    });
  }

  Color expiryColour(ExpiryEntry entry) {
    if (entry.daysRemaining < 0) return Colors.red;
    if (entry.daysRemaining <= 3) return Colors.deepOrange;
    if (entry.daysRemaining <= 7) return Colors.orange;
    return Colors.green;
  }

  String expiryMessage(ExpiryEntry entry) {
    if (entry.daysRemaining < 0) return 'Date passed';
    if (entry.daysRemaining == 0) return 'Expires today';
    if (entry.daysRemaining == 1) return '1 day remaining';

    return '${entry.daysRemaining} days remaining';
  }

  Widget buildCountBox(
    String label,
    int count,
    Color colour,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        vertical: 12,
        horizontal: 4,
      ),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            count.toString(),
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.bold,
              color: colour,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget buildExpirySummary() {
    return Card(
      color: Colors.white,
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.calendar_month,
                  color: Color(0xFF52796F),
                ),
                SizedBox(width: 8),
                Text(
                  'Expiry Overview',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (isLoadingExpiry)
              const Center(child: CircularProgressIndicator())
            else ...[
              Row(
                children: [
                  Expanded(
                    child: buildCountBox(
                      'Expired',
                      expiredCount,
                      Colors.red,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: buildCountBox(
                      'Within 3 days',
                      threeDayCount,
                      Colors.deepOrange,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: buildCountBox(
                      'Within 7 days',
                      sevenDayCount,
                      Colors.orange,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (expiryEntries
                  .where((e) => e.daysRemaining <= 7)
                  .isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'No upcoming expiry dates.\nYou are all up to date!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54),
                    ),
                  ),
                )
              else ...[
                const Text(
                  'Items to check',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                ...expiryEntries
                    .where((e) => e.daysRemaining <= 7)
                    .take(8)
                    .map((entry) {
                  final colour = expiryColour(entry);

                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => openSection(entry.sectionName),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 9,
                        horizontal: 4,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            entry.isUseBy
                                ? Icons.warning_amber_rounded
                                : Icons.event,
                            color: colour,
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.itemName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${entry.isUseBy ? 'Use by' : 'Best before'} · ${entry.sectionName}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                expiryMessage(entry),
                                style: TextStyle(
                                  color: colour,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                formatDate(entry.date),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.black54,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget buildSearchResults() {
    final results = filteredItems;

    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${results.length} matching item${results.length == 1 ? '' : 's'}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 8),
            if (results.isEmpty)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'No matching items found.',
                  style: TextStyle(color: Colors.black54),
                ),
              )
            else
              ...results.map((item) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFE4EEE9),
                    child: Icon(
                      item.inStock
                          ? Icons.inventory_2
                          : Icons.remove_shopping_cart,
                      color: const Color(0xFF52796F),
                    ),
                  ),
                  title: Text(
                    item.itemName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.sectionName),
                      if (item.bestBefore != null)
                        Text(
                          'Best before: ${formatDate(item.bestBefore)}',
                        ),
                      if (item.useBy != null)
                        Text(
                          'Use by: ${formatDate(item.useBy)}',
                        ),
                      Text(
                        item.inStock ? 'In stock' : 'Out of stock',
                        style: TextStyle(
                          color: item.inStock
                              ? Colors.green
                              : Colors.grey,
                        ),
                      ),
                      if (item.isExpired)
                        const Text(
                          'Expired',
                          style: TextStyle(
                            color: Colors.red,
                            fontWeight: FontWeight.bold,
                          ),
                        )
                      else if (item.isExpiringSoon)
                        const Text(
                          'Expiring within 7 days',
                          style: TextStyle(
                            color: Colors.deepOrange,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openSection(item.sectionName),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget buildSectionCard(KitchenSection section) {
    return Card(
      elevation: 1,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => openSection(section.name),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    section.icon,
                    size: 38,
                    color: const Color(0xFF52796F),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      section.name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: PopupMenuButton<String>(
              icon: const Icon(
                Icons.more_vert,
                color: Colors.black54,
              ),
              onSelected: (action) {
                showSectionMenu(section, action);
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'rename',
                  child: Row(
                    children: [
                      Icon(Icons.edit, size: 20),
                      SizedBox(width: 10),
                      Text('Rename'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete,
                        color: Colors.red,
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Text('Delete'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildFilterAndSort() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Filter items',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          value: selectedFilter,
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white,
            prefixIcon: const Icon(Icons.filter_list),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
          items: const [
            DropdownMenuItem(
              value: 'All items',
              child: Text('All items'),
            ),
            DropdownMenuItem(
              value: 'Expired',
              child: Text('Expired'),
            ),
            DropdownMenuItem(
              value: 'Expiring soon',
              child: Text('Expiring soon (within 7 days)'),
            ),
            DropdownMenuItem(
              value: 'Out of stock',
              child: Text('Out of stock'),
            ),
            DropdownMenuItem(
              value: 'In stock',
              child: Text('In stock'),
            ),
          ],
          onChanged: (value) {
            if (value == null) return;

            setState(() {
              selectedFilter = value;
            });
          },
        ),
        const SizedBox(height: 12),
        const Text(
          'Sort results',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          value: selectedSort,
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white,
            prefixIcon: const Icon(Icons.sort),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
          items: const [
            DropdownMenuItem(
              value: 'Name A-Z',
              child: Text('Name A-Z'),
            ),
            DropdownMenuItem(
              value: 'Name Z-A',
              child: Text('Name Z-A'),
            ),
            DropdownMenuItem(
              value: 'Earliest expiry',
              child: Text('Earliest expiry first'),
            ),
            DropdownMenuItem(
              value: 'Latest expiry',
              child: Text('Latest expiry first'),
            ),
          ],
          onChanged: (value) {
            if (value == null) return;

            setState(() {
              selectedSort = value;
            });
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final showResults =
        searchQuery.trim().isNotEmpty ||
        selectedFilter != 'All items';

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F2),
      appBar: AppBar(
        title: const Text(
          'Kitchen Inventory',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFFF5F6F2),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'My Kitchen',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose a storage section to view your items.',
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 16),

                  // Search bar
                  TextField(
                    controller: searchController,
                    onChanged: (value) {
                      setState(() {
                        searchQuery = value;
                      });
                    },
                    decoration: InputDecoration(
                      hintText: 'Search your kitchen...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                searchController.clear();
                                setState(() {
                                  searchQuery = '';
                                });
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  buildFilterAndSort(),

                  if (showResults) ...[
                    const SizedBox(height: 12),
                    buildSearchResults(),
                  ],

                  const SizedBox(height: 16),

                  buildExpirySummary(),

                  const SizedBox(height: 20),

                  const Text(
                    'Storage Sections',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),

                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: sections.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1.15,
                    ),
                    itemBuilder: (context, index) {
                      return buildSectionCard(sections[index]);
                    },
                  ),

                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: addSection,
                      icon: const Icon(Icons.add),
                      label: const Text('Add Section'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.all(16),
                        backgroundColor: const Color(0xFF52796F),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

