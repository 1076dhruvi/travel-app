import 'package:flutter/material.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';

class PackingChecklist extends StatefulWidget {
  final int tripId;
  final String location;
  final String date;

  const PackingChecklist({
    super.key,
    required this.tripId,
    required this.location,
    required this.date,
  });

  @override
  State<PackingChecklist> createState() => _PackingChecklistState();
}

class _PackingChecklistState extends State<PackingChecklist> {
  final TextEditingController itemController = TextEditingController();
  List<Map<String, dynamic>> items = [];

  @override
  void initState() {
    super.initState();
    _initChecklist();
  }

  // 🧠 SMART SUGGESTION LOGIC (PRESERVED)
  List<String> getSmartSuggestions(String location, String date) {
    List<String> items = [];
    location = location.toLowerCase();

    int month = 1;
    try {
      month = int.parse(date.split("/")[1]);
    } catch (_) {
      month = 1;
    }

    bool isWinter = (month == 12 || month == 1 || month == 2);
    bool isSummer = (month >= 3 && month <= 5);
    bool isPeakSummer = (month == 6);
    bool isRainy = (month == 7 || month == 8 || month == 9);
    bool isPostMonsoon = (month == 10);
    bool isEarlyWinter = (month == 11);

    bool isGoa = location.contains("goa");
    bool isBeach = isGoa || location.contains("beach");

    bool isColdPlace =
        location.contains("manali") ||
        location.contains("shimla") ||
        location.contains("kashmir") ||
        location.contains("leh") ||
        location.contains("ladakh") ||
        location.contains("gulmarg") ||
        location.contains("nainital") ||
        location.contains("mussoorie");

    if (isColdPlace) {
      items.addAll(["Heavy Jacket", "Thermal Wear", "Gloves", "Woolen Socks"]);
    }

    if (isBeach) {
      items.addAll(["Sunglasses", "Swimwear", "Sunscreen", "Flip Flops"]);
    }

    if (!isColdPlace && !isBeach) {
      if (isSummer) {
        items.addAll(["Light Cotton Clothes", "Cap", "Sunscreen"]);
      }
      if (isPeakSummer) {
        items.addAll([
          "Breathable Clothes",
          "Hat",
          "Electrolyte Pack",
          "Sunscreen",
        ]);
      }
      if (isRainy) {
        items.addAll([
          "Umbrella",
          "Raincoat",
          "Waterproof Bag",
          "Quick Dry Clothes",
          "Mosquito Repellent",
        ]);
      }
      if (isPostMonsoon) {
        items.addAll([
          "Light Jacket",
          "Comfortable Shoes",
          "Full Sleeve Shirt",
        ]);
      }
      if (isEarlyWinter) {
        items.addAll(["Sweater", "Light Jacket", "Warm Socks"]);
      }
      if (isWinter) {
        items.addAll([
          "Warm Jacket",
          "Full Sleeves",
          "Thermal Wear",
          "Warm Socks",
        ]);
      }
    }

    items.addAll([
      "Phone Charger",
      "Wallet",
      "ID Proof",
      "Power Bank",
      "First Aid / Meds",
    ]);

    return items.toSet().toList();
  }

  Future<void> _initChecklist() async {
    final existing = await DatabaseService().getPackingItems(widget.tripId);
    if (existing.isEmpty) {
      List<String> suggestions = getSmartSuggestions(
        widget.location,
        widget.date,
      );
      for (var item in suggestions) {
        await DatabaseService().insertPackingItem(widget.tripId, item);
      }
    }
    await _loadItems();
  }

  Future<void> _loadItems() async {
    final fetched = await DatabaseService().getPackingItems(widget.tripId);
    setState(() {
      items = fetched;
    });
  }

  Future<void> _addItem() async {
    final text = itemController.text.trim();
    if (text.isEmpty) return;

    await DatabaseService().insertPackingItem(widget.tripId, text);
    itemController.clear();
    await _loadItems();
  }

  Future<void> _toggleItem(int index) async {
    final item = items[index];
    final newDone = item['done'] == 0;
    await DatabaseService().updatePackingItem(item['id'], newDone);
    await _loadItems();
  }

  Future<void> _deleteItem(int index) async {
    final item = items[index];
    await DatabaseService().deletePackingItem(item['id']);
    await _loadItems();
  }

  int get completedCount => items.where((e) => e['done'] == 1).length;

  double get progressPercentage =>
      items.isEmpty ? 0.0 : (completedCount / items.length);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceBlueGrey,
      appBar: AppBar(
        backgroundColor: AppTheme.coastalNavyDark,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Packing Checklist",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Text(
              "Destination: ${widget.location}",
              style: const TextStyle(fontSize: 12, color: Colors.white70),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Progress Header Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: AppTheme.borderBlueGrey),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: AppTheme.coastalBlueLight,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.luggage_rounded,
                            color: AppTheme.coastalBlue,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          "Packed: $completedCount of ${items.length} items",
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textSlatePrimary,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: progressPercentage == 1.0
                            ? const Color(0xFFDCFCE7)
                            : AppTheme.coastalBlueLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        "${(progressPercentage * 100).round()}% Ready",
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: progressPercentage == 1.0
                              ? const Color(0xFF16A34A)
                              : AppTheme.coastalBlueDark,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progressPercentage,
                    minHeight: 8,
                    backgroundColor: AppTheme.surfaceBlueGrey,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppTheme.coastalBlue,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Add Item Input Row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: itemController,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSlatePrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: "Add personal packing item...",
                      prefixIcon: const Icon(
                        Icons.add_task_rounded,
                        color: AppTheme.coastalBlue,
                        size: 20,
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: AppTheme.borderBlueGrey,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: AppTheme.borderBlueGrey,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: AppTheme.coastalBlue,
                          width: 1.6,
                        ),
                      ),
                    ),
                    onSubmitted: (_) => _addItem(),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _addItem,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.coastalBlue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Icon(Icons.add_rounded, size: 22),
                ),
              ],
            ),
          ),

          // Items List
          Expanded(
            child: items.isEmpty
                ? const Center(
                    child: Text(
                      "All items packed or list is empty!",
                      style: TextStyle(color: AppTheme.textSlateSecondary),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final bool isDone = item['done'] == 1;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isDone
                                ? AppTheme.borderBlueGreyLight
                                : AppTheme.borderBlueGrey,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x040F172A),
                              blurRadius: 6,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 2,
                          ),
                          leading: Checkbox(
                            value: isDone,
                            activeColor: AppTheme.coastalBlue,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(5),
                            ),
                            onChanged: (_) => _toggleItem(index),
                          ),
                          title: Text(
                            item['name'] ?? "",
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isDone
                                  ? FontWeight.normal
                                  : FontWeight.w600,
                              color: isDone
                                  ? AppTheme.textCoastalMuted
                                  : AppTheme.textSlatePrimary,
                              decoration: isDone
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                              size: 20,
                            ),
                            onPressed: () => _deleteItem(index),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
