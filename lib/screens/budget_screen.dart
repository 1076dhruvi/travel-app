import 'package:flutter/material.dart';
import '../services/database_service.dart';
import '../theme/app_theme.dart';

class BudgetScreen extends StatefulWidget {
  final int tripId;

  const BudgetScreen({super.key, required this.tripId});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  final db = DatabaseService();

  final budgetController = TextEditingController();
  final daysController = TextEditingController();
  final expenseController = TextEditingController();
  final titleController = TextEditingController();

  double totalBudget = 0;
  int tripDays = 1;

  String selectedCategory = "Food";
  List<Map<String, dynamic>> expenses = [];

  final List<String> categories = [
    "Food",
    "Transport",
    "Stay",
    "Shopping",
    "Other",
  ];

  @override
  void initState() {
    super.initState();
    loadData();
  }

  void loadData() async {
    final trip = await db.getTrip(widget.tripId);
    final exp = await db.getExpenses(widget.tripId);

    if (!mounted) return;

    setState(() {
      if (trip != null) {
        totalBudget = (trip['budget'] ?? 0).toDouble();
        tripDays = trip['days'] ?? 1;

        budgetController.text = totalBudget == 0
            ? ""
            : totalBudget.toStringAsFixed(0);
        daysController.text = tripDays.toString();
      }

      expenses = exp;
    });
  }

  double get spent => expenses.fold(0, (sum, e) => sum + (e['amount'] ?? 0));

  double get remaining => totalBudget - spent;

  void saveBudget() async {
    double budget = double.tryParse(budgetController.text) ?? 0;
    int days = int.tryParse(daysController.text) ?? 1;

    await db.updateTripBudget(widget.tripId, budget, days);
    loadData();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Budget settings updated"),
        backgroundColor: AppTheme.coastalBlue,
      ),
    );
  }

  void addExpense() async {
    double amount = double.tryParse(expenseController.text) ?? 0;
    String title = titleController.text.trim();

    if (amount <= 0 || title.isEmpty) return;

    await db.addExpense(
      widget.tripId,
      title,
      amount,
      selectedCategory,
      DateTime.now().toIso8601String(),
    );

    String message = "Expense logged successfully";
    double expectedDaily = totalBudget / (tripDays == 0 ? 1 : tripDays);

    if (amount > expectedDaily && totalBudget > 0) {
      message = "High expense compared to planned daily budget";
    } else if (remaining - amount < 0 && totalBudget > 0) {
      message = "Budget exceeded!";
    } else if (spent > totalBudget * 0.8 && totalBudget > 0) {
      message = "You have reached 80% of your budget";
    }

    expenseController.clear();
    titleController.clear();

    loadData();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: message.contains("exceeded")
            ? Colors.redAccent
            : (message.contains("80%") || message.contains("High"))
            ? Colors.amber.shade800
            : AppTheme.coastalBlue,
      ),
    );
  }

  void deleteExpense(int id) async {
    final dbClient = await db.database;
    await dbClient.delete('expenses', where: 'id = ?', whereArgs: [id]);
    loadData();
  }

  IconData _getCategoryIcon(String cat) {
    switch (cat.toLowerCase()) {
      case 'food':
        return Icons.restaurant_rounded;
      case 'transport':
        return Icons.directions_bus_rounded;
      case 'stay':
        return Icons.hotel_rounded;
      case 'shopping':
        return Icons.shopping_bag_outlined;
      default:
        return Icons.receipt_long_rounded;
    }
  }

  Color _getCategoryColor(String cat) {
    switch (cat.toLowerCase()) {
      case 'food':
        return const Color(0xFFEA580C);
      case 'transport':
        return AppTheme.coastalBlue;
      case 'stay':
        return AppTheme.coastalBlueDark;
      case 'shopping':
        return const Color(0xFFE11D48);
      default:
        return AppTheme.coastalSand;
    }
  }

  @override
  Widget build(BuildContext context) {
    bool overBudget = totalBudget > 0 && remaining < 0;
    bool warning = totalBudget > 0 && spent > totalBudget * 0.8;

    return Scaffold(
      backgroundColor: AppTheme.surfaceBlueGrey,
      appBar: AppBar(
        backgroundColor: AppTheme.coastalBlue,
        title: const Text(
          "Trip Budget & Expenses",
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Budget Overview Hero Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  colors: overBudget
                      ? [const Color(0xFFDC2626), const Color(0xFF991B1B)]
                      : warning
                      ? [const Color(0xFFD97706), const Color(0xFFB45309)]
                      : [AppTheme.coastalBlue, AppTheme.coastalBlueDark],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x180F172A),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        "Trip Budget Overview",
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          overBudget
                              ? "Over Budget"
                              : (warning ? "Near Limit" : "On Track"),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "₹${spent.toStringAsFixed(0)} / ₹${totalBudget.toStringAsFixed(0)}",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: totalBudget == 0
                          ? 0.0
                          : (spent / totalBudget).clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor: Colors.white.withValues(alpha: 0.25),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        "Remaining: ₹${remaining.toStringAsFixed(0)}",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        "$tripDays Days Planned",
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Budget Settings Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.borderBlueGrey),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x060F172A),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Budget Allocation",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textSlatePrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: budgetController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: "Total Budget (₹)",
                      prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: daysController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: "Trip Days",
                      prefixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.coastalBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: saveBudget,
                      child: const Text(
                        "Save Budget Settings",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Add Expense Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.borderBlueGrey),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x060F172A),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Log an Expense",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textSlatePrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleController,
                    decoration: const InputDecoration(
                      labelText: "Expense Description",
                      hintText: "e.g. Lunch at Cafe Leopold",
                      prefixIcon: Icon(Icons.edit_note_rounded, size: 20),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: expenseController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: "Amount (₹)",
                      prefixIcon: Icon(Icons.currency_rupee_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCategory,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: "Category",
                      prefixIcon: Icon(Icons.category_rounded, size: 18),
                    ),
                    items: categories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c,
                            child: Text(c, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => selectedCategory = v);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.coastalBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: addExpense,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text(
                        "Add Expense",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Expense History List
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  "Expense History",
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textSlatePrimary,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  "${expenses.length} Records",
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSlateSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            if (expenses.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.borderBlueGrey),
                ),
                child: const Center(
                  child: Text(
                    "No expenses recorded yet. Log your first expense above.",
                    style: TextStyle(
                      color: AppTheme.textSlateSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
              )
            else
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: expenses.length,
                itemBuilder: (context, index) {
                  final e = expenses[index];
                  final cat = e['category']?.toString() ?? 'Other';
                  final catColor = _getCategoryColor(cat);
                  final catIcon = _getCategoryIcon(cat);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.borderBlueGrey),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x040F172A),
                          blurRadius: 6,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                      leading: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(catIcon, color: catColor, size: 22),
                      ),
                      title: Text(
                        e['title']?.toString() ?? "Expense",
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppTheme.textSlatePrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        cat,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSlateSecondary,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "₹${(e['amount'] ?? 0).toString()}",
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textSlatePrimary,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                              size: 20,
                            ),
                            onPressed: () => deleteExpense(e['id']),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
