import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/finance_model.dart';
import 'activation_screen.dart';

Map<String, List<String>> globalNestedExpenseCategories = {};

List<PersonData> _decodePersonsJson(String jsonStr, {String idPrefix = ''}) {
  final List decoded = jsonDecode(jsonStr);
  return decoded.map((pMap) {
    final entriesList = (pMap['entries'] as List? ?? [])
        .map((eMap) => FinanceItem(
              id: eMap['id']?.toString() ?? DateTime.now().toString(),
              title: eMap['title']?.toString() ?? '',
              amount: (eMap['amount'] as num? ?? 0).toDouble(),
              person: eMap['person']?.toString() ?? '',
              category: eMap['category']?.toString() ?? '',
              depositAccount: eMap['depositAccount']?.toString() ?? 'Cash',
              date: eMap['date']?.toString() ?? '',
              description: eMap['description']?.toString() ?? '',
            ))
        .toList();
    final banksList = List<String>.from(pMap['bankAccounts'] ?? []);
    final rawId = pMap['id']?.toString() ?? DateTime.now().toString();
    return PersonData(
      id: idPrefix.isEmpty ? rawId : '${idPrefix}_$rawId',
      name: pMap['name']?.toString() ?? '',
      bankAccounts: banksList,
      entries: entriesList,
    );
  }).where((p) => p.name.trim().isNotEmpty).toList();
}

/// Call this from anywhere (e.g., onRestored in BackupRestoreBar)
/// to reload Expense & shared Person/Category data from SharedPreferences.
Future<void> loadExpenseScreenData() async {
  final prefs = await SharedPreferences.getInstance();
  final Map<String, PersonData> mergedByName = {};
  for (final existing in globalPersons) {
    if (existing.name.trim().isNotEmpty) {
      mergedByName[existing.name.trim().toLowerCase()] = existing;
    }
  }
  for (final key in [
    'saved_global_persons',
    'saved_income_persons',
    'saved_persons'
  ]) {
    final str = prefs.getString(key);
    if (str != null && str.trim().isNotEmpty) {
      try {
        final loaded = _decodePersonsJson(str);
        for (final p in loaded) {
          final k = p.name.trim().toLowerCase();
          if (!mergedByName.containsKey(k)) {
            mergedByName[k] = p;
          } else {
            final target = mergedByName[k]!;
            for (final b in p.bankAccounts) {
              if (!target.bankAccounts.contains(b)) {
                target.bankAccounts.add(b);
              }
            }
            for (final e in p.entries) {
              if (!target.entries
                  .any((existingEntry) => existingEntry.id == e.id)) {
                target.entries.add(e);
              }
            }
          }
        }
      } catch (_) {}
    }
  }
  if (mergedByName.isNotEmpty) {
    globalPersons = mergedByName.values.toList();
  }
  final categoriesStr = prefs.getString('saved_expense_categories');
  if (categoriesStr != null && categoriesStr.trim().isNotEmpty) {
    final List decodedCats = jsonDecode(categoriesStr);
    globalExpenseCategories = decodedCats
        .map((cMap) {
          return ExpenseCategoryData(
            name: cMap['name']?.toString() ?? '',
            subCategories: List<String>.from(cMap['subCategories'] ?? []),
          );
        })
        .where((c) => c.name.trim().isNotEmpty)
        .toList();
  }
  final nestedStr = prefs.getString('saved_expense_nested_map');
  if (nestedStr != null && nestedStr.trim().isNotEmpty) {
    final Map<String, dynamic> decodedNested = jsonDecode(nestedStr);
    globalNestedExpenseCategories = decodedNested.map((key, value) {
      return MapEntry(key, List<String>.from(value ?? []));
    });
  }
}

List<PersonData> _getCombinedPersons() {
  final Map<String, PersonData> byName = {};
  for (var p in globalPersons) {
    final key = p.name.trim();
    if (key.isEmpty) continue;
    byName[key.toLowerCase()] = p;
  }
  for (var p in globalPersons) {
    for (var e in p.entries) {
      final entryPersonName = e.person.trim();
      if (entryPersonName.isNotEmpty &&
          !byName.containsKey(entryPersonName.toLowerCase())) {
        byName[entryPersonName.toLowerCase()] = PersonData(
          id: 'auto_$entryPersonName',
          name: entryPersonName,
          bankAccounts: [],
          entries: [],
        );
      }
    }
  }
  return byName.values.toList();
}

List<String> _getChildrenForPath(String path) {
  final Set<String> children = {};
  final rootCat = globalExpenseCategories.firstWhere(
    (c) => c.name == path,
    orElse: () => ExpenseCategoryData(name: '', subCategories: []),
  );
  if (rootCat.name.isNotEmpty) {
    children.addAll(rootCat.subCategories);
  }
  if (globalNestedExpenseCategories.containsKey(path)) {
    children.addAll(globalNestedExpenseCategories[path]!);
  }
  return children.toList();
}

void _addChildToPath(String parentPath, String childName) {
  final rootIndex =
      globalExpenseCategories.indexWhere((c) => c.name == parentPath);
  if (rootIndex != -1) {
    if (!globalExpenseCategories[rootIndex].subCategories.contains(childName)) {
      globalExpenseCategories[rootIndex].subCategories.add(childName);
    }
  }
  final nestedList =
      globalNestedExpenseCategories.putIfAbsent(parentPath, () => []);
  if (!nestedList.contains(childName)) {
    nestedList.add(childName);
  }
}

void _renameChildInPath(String parentPath, String oldName, String newName) {
  final rootIndex =
      globalExpenseCategories.indexWhere((c) => c.name == parentPath);
  if (rootIndex != -1) {
    final subs = globalExpenseCategories[rootIndex].subCategories;
    final idx = subs.indexOf(oldName);
    if (idx != -1) {
      subs[idx] = newName;
    }
  }
  final nestedList = globalNestedExpenseCategories[parentPath];
  if (nestedList != null) {
    final idx = nestedList.indexOf(oldName);
    if (idx != -1) {
      nestedList[idx] = newName;
    }
  }
}

void _removeChildFromPath(String parentPath, String childName) {
  final rootIndex =
      globalExpenseCategories.indexWhere((c) => c.name == parentPath);
  if (rootIndex != -1) {
    globalExpenseCategories[rootIndex].subCategories.remove(childName);
  }
  globalNestedExpenseCategories[parentPath]?.remove(childName);
}

/// Only Expense Categories & their nested/sub-categories (no Income categories).
List<String> _collectAllCategoryOptions({String? ensureInclude}) {
  final Set<String> options = {};
  void walk(String currentPath) {
    if (currentPath.trim().isNotEmpty) {
      options.add(currentPath.trim());
    }
    for (var child in _getChildrenForPath(currentPath)) {
      walk("$currentPath - $child");
    }
  }
  for (var cat in globalExpenseCategories) {
    walk(cat.name);
  }
  for (var key in globalNestedExpenseCategories.keys) {
    bool isExpenseKey = globalExpenseCategories.any((c) =>
        c.name == key || key.startsWith("${c.name} - "));
    if (isExpenseKey) {
      walk(key);
    }
  }
  if (ensureInclude != null && ensureInclude.trim().isNotEmpty) {
    final trimmed = ensureInclude.trim();
    bool isExpenseCat = globalExpenseCategories.any(
        (c) => c.name == trimmed || trimmed.startsWith("${c.name} - "));
    if (isExpenseCat) {
      options.add(trimmed);
    }
  }
  return options.toList();
}

Future<void> _saveFinancePrefs() async {
  final prefs = await SharedPreferences.getInstance();
  var personsData = globalPersons
      .map((p) => {
            'id': p.id,
            'name': p.name,
            'bankAccounts': p.bankAccounts,
            'entries': p.entries
                .map((e) => {
                      'id': e.id,
                      'title': e.title,
                      'amount': e.amount,
                      'person': e.person,
                      'category': e.category,
                      'depositAccount': e.depositAccount,
                      'date': e.date,
                      'description': e.description,
                    })
                .toList(),
          })
      .toList();
  var categoriesData = globalExpenseCategories
      .map((c) => {
            'name': c.name,
            'subCategories': c.subCategories,
          })
      .toList();
  await prefs.setString('saved_global_persons', jsonEncode(personsData));
  await prefs.setString('saved_expense_categories', jsonEncode(categoriesData));
  await prefs.setString(
      'saved_expense_nested_map', jsonEncode(globalNestedExpenseCategories));
}

Future<bool> _confirmDeleteDialog(
    BuildContext context, String title, String message) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(dialogCtx, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return result == true;
}

Future<bool> _confirmDeleteEntry(BuildContext context, FinanceItem entry) async {
  return _confirmDeleteDialog(
    context,
    'Confirm Delete',
    'Are you sure you want to delete "${entry.category}" (₹${entry.amount.abs().toStringAsFixed(2)})?',
  );
}

DateTime? _parseFinanceDate(String text) {
  try {
    List<String> parts = text.trim().split('-');
    if (parts.length == 3) {
      int day = int.parse(parts[0]);
      int month = int.parse(parts[1]);
      int year = int.parse(parts[2]);
      return DateTime(year, month, day);
    }
  } catch (_) {}
  return null;
}

bool _isFinanceDateInRange(String dateStr, String? fromStr, String? toStr) {
  if ((fromStr == null || fromStr.trim().isEmpty) &&
      (toStr == null || toStr.trim().isEmpty)) {
    return true;
  }
  DateTime? entryDate = _parseFinanceDate(dateStr);
  if (entryDate == null) return true;
  DateTime? fDate = _parseFinanceDate(fromStr ?? '');
  DateTime? tDate = _parseFinanceDate(toStr ?? '');
  if (fDate != null) {
    DateTime start = DateTime(fDate.year, fDate.month, fDate.day);
    if (entryDate.isBefore(start)) return false;
  }
  if (tDate != null) {
    DateTime end = DateTime(tDate.year, tDate.month, tDate.day, 23, 59, 59);
    if (entryDate.isAfter(end)) return false;
  }
  return true;
}

bool _isFinanceExpenseEntry(FinanceItem entry) {
  bool isJournalOrTransfer =
      entry.category.toLowerCase().contains('journal') ||
          entry.category.toLowerCase().contains('transfer');
  return (entry.amount < 0 || entry.amount == 0.0) && !isJournalOrTransfer;
}

bool _isFinanceIncomeEntry(FinanceItem entry) {
  bool isJournalOrTransfer =
      entry.category.toLowerCase().contains('journal') ||
          entry.category.toLowerCase().contains('transfer');
  return entry.amount > 0 && !isJournalOrTransfer;
}

bool _isFinanceTransferEntry(FinanceItem entry) {
  return entry.category.toLowerCase().contains('transfer') ||
      entry.category.toLowerCase().contains('journal');
}

bool _isFinanceCreditCardEntry(FinanceItem entry) {
  return entry.depositAccount.toLowerCase().contains('credit card') ||
      entry.category.toLowerCase().contains('credit card');
}

class ExpenceScreen extends StatefulWidget {
  const ExpenceScreen({super.key});
  @override
  State<ExpenceScreen> createState() => _ExpenceScreenState();
}

class _ExpenceScreenState extends State<ExpenceScreen> {
  final TextEditingController fromDateController = TextEditingController();
  final TextEditingController toDateController = TextEditingController();
  final TextEditingController personSearchController = TextEditingController();
  final TextEditingController categorySearchController = TextEditingController();
  String? selectedFilterPerson;
  String? selectedFilterCategory;
  String? selectedFilterPaidBy;
  String? selectedFilterPaidByCategory;

  @override
  void initState() {
    super.initState();
    _setDefaultMonthDates();
    _loadDataAndRefresh();
  }

  void _setDefaultMonthDates() {
    DateTime now = DateTime.now();
    DateTime firstDayOfMonth = DateTime(now.year, now.month, 1);
    fromDateController.text =
        "${firstDayOfMonth.day.toString().padLeft(2, '0')}-${firstDayOfMonth.month.toString().padLeft(2, '0')}-${firstDayOfMonth.year}";
    toDateController.text =
        "${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year}";
  }

  Future<void> _loadDataAndRefresh() async {
    await loadExpenseScreenData();
    if (mounted) {
      setState(() {});
    }
  }

  void _showExpensePersonDialog({PersonData? person}) {
    final controller = TextEditingController(text: person?.name ?? '');
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(person == null ? 'Add Expense Person' : 'Edit Person'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
              labelText: 'Person Name', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white),
            onPressed: () async {
              if (!await ActivationHelper.ensureCanModify(context)) return;
              final trimmed = controller.text.trim();
              if (trimmed.isNotEmpty) {
                setState(() {
                  if (person == null) {
                    final newPerson = PersonData(
                      id: DateTime.now().toString(),
                      name: trimmed,
                      bankAccounts: [],
                      entries: [],
                    );
                    if (!globalPersons.any((p) =>
                        p.name.trim().toLowerCase() == trimmed.toLowerCase())) {
                      globalPersons.add(newPerson);
                    }
                  } else {
                    if (!globalPersons.contains(person)) {
                      globalPersons.add(person);
                    }
                    person.name = trimmed;
                  }
                });
                await _saveFinancePrefs();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showExpenseCategoryDialog(
      {ExpenseCategoryData? oldCategory, int? index}) {
    final controller = TextEditingController(text: oldCategory?.name ?? '');
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title:
            Text(oldCategory == null ? 'Add Expense Category' : 'Edit Category'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
              labelText: 'Category Name', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white),
            onPressed: () async {
              if (!await ActivationHelper.ensureCanModify(context)) return;
              String name = controller.text.trim();
              if (name.isNotEmpty) {
                setState(() {
                  if (oldCategory == null) {
                    if (!globalExpenseCategories
                        .any((cat) => cat.name == name)) {
                      globalExpenseCategories.add(
                          ExpenseCategoryData(name: name, subCategories: []));
                    }
                  } else if (index != null) {
                    globalExpenseCategories[index].name = name;
                  }
                });
                await _saveFinancePrefs();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final combinedPersons = _getCombinedPersons();
    double totalExpenses = 0;
    double lifetimeExpenses = 0;
    double lifetimeIncome = 0;
    double totalNegativeBalance = 0;
    List allStatementEntries = [];
    List allPaidByEntries = [];
    for (var person in globalPersons) {
      double pIncAll = 0;
      double pExpAll = 0;
      double pTransAll = 0;
      for (var entry in person.entries) {
        if (_isFinanceTransferEntry(entry)) {
          pTransAll += entry.amount;
        } else {
          if (entry.amount > 0) {
            pIncAll += entry.amount;
          } else if (entry.amount < 0) {
            double absAmt = entry.amount.abs();
            pExpAll += absAmt;
            if (_isFinanceCreditCardEntry(entry)) {
              pExpAll -= absAmt;
            }
          }
        }
        if (_isFinanceExpenseEntry(entry)) {
          lifetimeExpenses += entry.amount.abs();
        } else if (_isFinanceIncomeEntry(entry)) {
          lifetimeIncome += entry.amount;
        }
        if (_isFinanceDateInRange(
            entry.date, fromDateController.text, toDateController.text)) {
          if (_isFinanceExpenseEntry(entry)) {
            totalExpenses += entry.amount.abs();
            String paidBy = person.name;
            String narration = entry.description;
            if (entry.description.contains("Paid by ")) {
              try {
                var parts = entry.description.split(" | ");
                paidBy = parts[0].replaceAll("Paid by ", "").trim();
                narration = parts.length > 1 ? parts.sublist(1).join(" | ") : "";
              } catch (_) {}
            }
            allStatementEntries.add({
              'entry': entry,
              'date': entry.date,
              'expensePerson': entry.person,
              'category': entry.category,
              'paidBy': paidBy,
              'narration': narration,
              'amount': entry.amount.abs(),
            });
            allPaidByEntries.add({
              'entry': entry,
              'date': entry.date,
              'expensePerson': entry.person,
              'category': entry.category,
              'paidBy': paidBy,
              'account': entry.depositAccount,
              'narration': narration,
              'amount': entry.amount.abs(),
            });
          }
        }
      }
      double pNet = (pIncAll - pExpAll) + pTransAll;
      if (pNet < -0.0001) {
        totalNegativeBalance += pNet.abs();
      }
    }
    double netBalance = lifetimeIncome - lifetimeExpenses;
    double appDeficitBalance = totalNegativeBalance;
    String pSearch = personSearchController.text.trim().toLowerCase();
    List<PersonData> filteredPersonsList = combinedPersons.where((p) {
      return pSearch.isEmpty || p.name.toLowerCase().contains(pSearch);
    }).toList();
    String cSearch = categorySearchController.text.trim().toLowerCase();
    List<ExpenseCategoryData> filteredCategoriesList =
        globalExpenseCategories.where((c) {
      return cSearch.isEmpty || c.name.toLowerCase().contains(cSearch);
    }).toList();
    List filteredStatement = allStatementEntries.where((item) {
      FinanceItem e = item['entry'];
      bool matchesPerson = selectedFilterPerson == null ||
          selectedFilterPerson == 'All' ||
          e.person == selectedFilterPerson;
      bool matchesCategory = selectedFilterCategory == null ||
          selectedFilterCategory == 'All' ||
          e.category.startsWith(selectedFilterCategory!);
      return matchesPerson && matchesCategory;
    }).toList();
    double statementTotalAmount = filteredStatement.fold(
        0.0, (sum, item) => sum + (item['amount'] as double));
    List filteredPaidByStatement = allPaidByEntries.where((item) {
      FinanceItem e = item['entry'];
      String paidByPerson = item['paidBy'].toString();
      bool matchesPaidBy = selectedFilterPaidBy == null ||
          selectedFilterPaidBy == 'All' ||
          paidByPerson == selectedFilterPaidBy;
      bool matchesCategory = selectedFilterPaidByCategory == null ||
          selectedFilterPaidByCategory == 'All' ||
          e.category.startsWith(selectedFilterPaidByCategory!);
      return matchesPaidBy && matchesCategory;
    }).toList();
    double totalPaidAmount = filteredPaidByStatement.fold(
        0.0, (sum, item) => sum + (item['amount'] as double));

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Expense Management & Statements',
              style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.red.shade700,
          foregroundColor: Colors.white,
          bottom: const TabBar(
            isScrollable: true,
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(icon: Icon(Icons.person), text: 'Persons'),
              Tab(icon: Icon(Icons.category), text: 'Categories'),
              Tab(icon: Icon(Icons.receipt_long), text: 'Expense Statement'),
              Tab(icon: Icon(Icons.payment), text: 'Paid By Statement'),
            ],
          ),
        ),
        body: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              color: Colors.red.shade50,
              child: Row(
                children: [
                  Expanded(
                    child: Card(
                      color: Colors.red.shade700,
                      elevation: 2,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Total Expenses',
                                style: TextStyle(
                                    color: Colors.white70, fontSize: 11)),
                            const SizedBox(height: 2),
                            Text('₹${totalExpenses.toStringAsFixed(2)}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Card(
                      color: netBalance >= 0
                          ? Colors.blue.shade700
                          : Colors.red.shade900,
                      elevation: 2,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Net Balance',
                                style: TextStyle(
                                    color: Colors.white70, fontSize: 11)),
                            const SizedBox(height: 2),
                            Text(
                              '₹${netBalance.toStringAsFixed(2)} (App: ₹${appDeficitBalance.toStringAsFixed(0)})',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              color: Colors.red.shade50,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: fromDateController,
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(
                                labelText: 'From',
                                border: OutlineInputBorder(),
                                isDense: true,
                                fillColor: Colors.white,
                                filled: true,
                                contentPadding: EdgeInsets.all(6)),
                            onChanged: (val) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: TextField(
                            controller: toDateController,
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(
                                labelText: 'To',
                                border: OutlineInputBorder(),
                                isDense: true,
                                fillColor: Colors.white,
                                filled: true,
                                contentPadding: EdgeInsets.all(6)),
                            onChanged: (val) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: personSearchController,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'Search...',
                        prefixIcon: Icon(Icons.search, size: 16),
                        border: OutlineInputBorder(),
                        isDense: true,
                        fillColor: Colors.white,
                        filled: true,
                        contentPadding: EdgeInsets.all(6),
                      ),
                      onChanged: (val) {
                        categorySearchController.text = val;
                        setState(() {});
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh,
                        color: Colors.red, size: 18),
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    onPressed: () {
                      setState(() {
                        _setDefaultMonthDates();
                      });
                    },
                  )
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  // Tab 1: Persons
                  Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Expense Persons',
                                style: TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.bold)),
                            ElevatedButton.icon(
                              onPressed: () => _showExpensePersonDialog(),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('Add Person',
                                  style: TextStyle(fontSize: 12)),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.red.shade700,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: filteredPersonsList.isEmpty
                              ? const Center(child: Text('No persons found.'))
                              : ListView.builder(
                                  itemCount: filteredPersonsList.length,
                                  itemBuilder: (context, index) {
                                    final person = filteredPersonsList[index];
                                    double personExpense = 0;
                                    for (var p in globalPersons) {
                                      for (var e in p.entries) {
                                        if (_isFinanceExpenseEntry(e) &&
                                            _isFinanceDateInRange(
                                                e.date,
                                                fromDateController.text,
                                                toDateController.text) &&
                                            e.person == person.name) {
                                          personExpense += e.amount.abs();
                                        }
                                      }
                                    }
                                    return Card(
                                      elevation: 1,
                                      margin: const EdgeInsets.only(bottom: 6),
                                      child: ListTile(
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                        leading: const CircleAvatar(
                                            backgroundColor: Colors.red,
                                            radius: 16,
                                            child: Icon(Icons.person,
                                                color: Colors.white, size: 18)),
                                        title: Text(person.name,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14)),
                                        subtitle: Text(
                                            'Total Exp: ₹${personExpense.toStringAsFixed(2)} | Acc: ${person.bankAccounts.isEmpty ? "Cash" : person.bankAccounts.join(", ")}',
                                            style:
                                                const TextStyle(fontSize: 11)),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            InkWell(
                                                onTap: () =>
                                                    _showExpensePersonDialog(
                                                        person: person),
                                                child: const Padding(
                                                    padding: EdgeInsets.all(4),
                                                    child: Icon(Icons.edit,
                                                        size: 16,
                                                        color: Colors.blue))),
                                            InkWell(
                                              onTap: () async {
                                                if (!await ActivationHelper
                                                    .ensureCanModify(
                                                        context)) return;
                                                final ok =
                                                    await _confirmDeleteDialog(
                                                        context,
                                                        'Confirm Delete',
                                                        'Delete person "${person.name}"?');
                                                if (!ok) return;
                                                setState(() {
                                                  globalPersons.removeWhere(
                                                      (p) => p.id == person.id);
                                                });
                                                await _saveFinancePrefs();
                                              },
                                              child: const Padding(
                                                  padding: EdgeInsets.all(4),
                                                  child: Icon(Icons.delete,
                                                      size: 16,
                                                      color: Colors.red)),
                                            ),
                                          ],
                                        ),
                                        onTap: () {
                                          if (!globalPersons.contains(person)) {
                                            globalPersons.add(person);
                                          }
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) =>
                                                  ExpensePersonDetailScreen(
                                                person: person,
                                                fromDateStr:
                                                    fromDateController.text,
                                                toDateStr: toDateController.text,
                                              ),
                                            ),
                                          ).then((_) async {
                                            await _saveFinancePrefs();
                                            setState(() {});
                                          });
                                        },
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                  // Tab 2: Categories
                  Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Expense Categories',
                                style: TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.bold)),
                            ElevatedButton.icon(
                              onPressed: () => _showExpenseCategoryDialog(),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('Add Category',
                                  style: TextStyle(fontSize: 12)),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.red.shade700,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4)),
                            )
                          ],
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: filteredCategoriesList.isEmpty
                              ? const Center(
                                  child: Text('No expense categories found.'))
                              : ListView.builder(
                                  itemCount: filteredCategoriesList.length,
                                  itemBuilder: (context, index) {
                                    final cat = filteredCategoriesList[index];
                                    int actualIndex =
                                        globalExpenseCategories.indexOf(cat);
                                    final directChildren =
                                        _getChildrenForPath(cat.name);
                                    double categoryTotal = 0;
                                    for (var p in globalPersons) {
                                      for (var e in p.entries) {
                                        if (e.category.startsWith(cat.name) &&
                                            _isFinanceDateInRange(
                                                e.date,
                                                fromDateController.text,
                                                toDateController.text) &&
                                            _isFinanceExpenseEntry(e)) {
                                          categoryTotal += e.amount.abs();
                                        }
                                      }
                                    }
                                    return Card(
                                      elevation: 1,
                                      margin: const EdgeInsets.only(bottom: 6),
                                      child: ListTile(
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                        leading: const CircleAvatar(
                                            backgroundColor: Colors.red,
                                            radius: 16,
                                            child: Icon(Icons.shopping_cart,
                                                color: Colors.white, size: 16)),
                                        title: Text(cat.name,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14)),
                                        subtitle: Text(
                                            'Total: ₹${categoryTotal.toStringAsFixed(2)} | Sub: ${directChildren.isEmpty ? "None" : directChildren.join(", ")}',
                                            style: TextStyle(
                                                color: Colors.red.shade800,
                                                fontSize: 11)),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            InkWell(
                                                onTap: () =>
                                                    _showExpenseCategoryDialog(
                                                        oldCategory: cat,
                                                        index: actualIndex),
                                                child: const Padding(
                                                    padding: EdgeInsets.all(4),
                                                    child: Icon(Icons.edit,
                                                        size: 16,
                                                        color: Colors.blue))),
                                            InkWell(
                                              onTap: () async {
                                                if (!await ActivationHelper
                                                    .ensureCanModify(
                                                        context)) return;
                                                final ok =
                                                    await _confirmDeleteDialog(
                                                        context,
                                                        'Confirm Delete',
                                                        'Delete category "${cat.name}"?');
                                                if (!ok) return;
                                                setState(() {
                                                  globalExpenseCategories
                                                      .removeAt(actualIndex);
                                                });
                                                await _saveFinancePrefs();
                                              },
                                              child: const Padding(
                                                  padding: EdgeInsets.all(4),
                                                  child: Icon(Icons.delete,
                                                      size: 16,
                                                      color: Colors.red)),
                                            ),
                                          ],
                                        ),
                                        onTap: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) =>
                                                  ExpenseCategoryDetailScreen(
                                                categoryData: cat,
                                                categoryPath: cat.name,
                                                fromDateStr:
                                                    fromDateController.text,
                                                toDateStr: toDateController.text,
                                              ),
                                            ),
                                          ).then((_) async {
                                            await _saveFinancePrefs();
                                            setState(() {});
                                          });
                                        },
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                  // Tab 3: Expense Statement
                  Padding(
                    padding: const EdgeInsets.all(6.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: selectedFilterPerson ?? 'All',
                                decoration: const InputDecoration(
                                    labelText: 'Filter Person',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.all(6)),
                                items: [
                                  'All',
                                  ...combinedPersons.map((p) => p.name)
                                ]
                                    .map((name) => DropdownMenuItem(
                                        value: name,
                                        child: Text(name,
                                            style: const TextStyle(
                                                fontSize: 12))))
                                    .toList(),
                                onChanged: (val) => setState(
                                    () => selectedFilterPerson = val),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: selectedFilterCategory ?? 'All',
                                decoration: const InputDecoration(
                                    labelText: 'Filter Category',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.all(6)),
                                items: [
                                  'All',
                                  ...globalExpenseCategories.map((c) => c.name)
                                ]
                                    .map((cat) => DropdownMenuItem(
                                        value: cat,
                                        child: Text(cat,
                                            style: const TextStyle(
                                                fontSize: 12))))
                                    .toList(),
                                onChanged: (val) => setState(
                                    () => selectedFilterCategory = val),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: filteredStatement.isEmpty
                              ? const Center(
                                  child: Text('No statement records found.'))
                              : SingleChildScrollView(
                                  scrollDirection: Axis.vertical,
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Table(
                                      border: TableBorder.all(
                                          color: Colors.grey.shade300),
                                      defaultVerticalAlignment:
                                          TableCellVerticalAlignment.middle,
                                      columnWidths: const {
                                        0: IntrinsicColumnWidth(),
                                        1: IntrinsicColumnWidth(),
                                        2: IntrinsicColumnWidth(),
                                        3: IntrinsicColumnWidth(),
                                        4: IntrinsicColumnWidth(),
                                        5: IntrinsicColumnWidth(),
                                      },
                                      children: [
                                        TableRow(
                                          decoration: BoxDecoration(
                                              color: Colors.red.shade700),
                                          children: const [
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Date',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Expense Person',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Category',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Paid By',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Narration',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Amount (₹)',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                          ],
                                        ),
                                        ...filteredStatement.map((row) {
                                          return TableRow(
                                            children: [
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['date'].toString(),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['expensePerson']
                                                          .toString(),
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['category'].toString(),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['paidBy'].toString(),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['narration']
                                                              .toString()
                                                              .isEmpty
                                                          ? '-'
                                                          : row['narration']
                                                              .toString(),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      '₹${(row['amount'] as double).toStringAsFixed(2)}',
                                                      style: const TextStyle(
                                                          color: Colors.red,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 12))),
                                            ],
                                          );
                                        }),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.red.shade100,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.red.shade300),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Statement Total:',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold)),
                              Text('₹${statementTotalAmount.toStringAsFixed(2)}',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.red.shade900)),
                            ],
                          ),
                        )
                      ],
                    ),
                  ),
                  // Tab 4: Paid By Statement
                  Padding(
                    padding: const EdgeInsets.all(6.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: selectedFilterPaidBy ?? 'All',
                                decoration: const InputDecoration(
                                    labelText: 'Filter Payer',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.all(6)),
                                items: [
                                  'All',
                                  ...combinedPersons.map((p) => p.name)
                                ]
                                    .map((name) => DropdownMenuItem(
                                        value: name,
                                        child: Text(name,
                                            style: const TextStyle(
                                                fontSize: 12))))
                                    .toList(),
                                onChanged: (val) => setState(
                                    () => selectedFilterPaidBy = val),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: selectedFilterPaidByCategory ?? 'All',
                                decoration: const InputDecoration(
                                    labelText: 'Filter Category',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.all(6)),
                                items: [
                                  'All',
                                  ...globalExpenseCategories.map((c) => c.name)
                                ]
                                    .map((cat) => DropdownMenuItem(
                                        value: cat,
                                        child: Text(cat,
                                            style: const TextStyle(
                                                fontSize: 12))))
                                    .toList(),
                                onChanged: (val) => setState(
                                    () => selectedFilterPaidByCategory = val),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: filteredPaidByStatement.isEmpty
                              ? const Center(
                                  child: Text('No paid-by records found.'))
                              : SingleChildScrollView(
                                  scrollDirection: Axis.vertical,
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Table(
                                      border: TableBorder.all(
                                          color: Colors.grey.shade300),
                                      defaultVerticalAlignment:
                                          TableCellVerticalAlignment.middle,
                                      columnWidths: const {
                                        0: IntrinsicColumnWidth(),
                                        1: IntrinsicColumnWidth(),
                                        2: IntrinsicColumnWidth(),
                                        3: IntrinsicColumnWidth(),
                                        4: IntrinsicColumnWidth(),
                                        5: IntrinsicColumnWidth(),
                                        6: IntrinsicColumnWidth(),
                                      },
                                      children: [
                                        TableRow(
                                          decoration: BoxDecoration(
                                              color: Colors.red.shade700),
                                          children: const [
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Date',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Payer',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('For Person',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Category',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Account',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Narration',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                            Padding(
                                                padding: EdgeInsets.all(6.0),
                                                child: Text('Amount (₹)',
                                                    style: TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 12))),
                                          ],
                                        ),
                                        ...filteredPaidByStatement.map((row) {
                                          return TableRow(
                                            children: [
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['date'].toString(),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['paidBy'].toString(),
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          color: Colors.blue,
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['expensePerson']
                                                          .toString(),
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['category'].toString(),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['account'].toString(),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      row['narration']
                                                              .toString()
                                                              .isEmpty
                                                          ? '-'
                                                          : row['narration']
                                                              .toString(),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                              Padding(
                                                  padding: const EdgeInsets.all(
                                                      6.0),
                                                  child: Text(
                                                      '₹${(row['amount'] as double).toStringAsFixed(2)}',
                                                      style: const TextStyle(
                                                          color: Colors.red,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 12))),
                                            ],
                                          );
                                        }),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.red.shade100,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.red.shade300),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Total Paid:',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold)),
                              Text('₹${totalPaidAmount.toStringAsFixed(2)}',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.red.shade900)),
                            ],
                          ),
                        )
                      ],
                    ),
                  )
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Nested Category Screen ---
class ExpenseCategoryDetailScreen extends StatefulWidget {
  final ExpenseCategoryData categoryData;
  final String categoryPath;
  final String? fromDateStr;
  final String? toDateStr;
  const ExpenseCategoryDetailScreen({
    super.key,
    required this.categoryData,
    required this.categoryPath,
    this.fromDateStr,
    this.toDateStr,
  });
  @override
  State<ExpenseCategoryDetailScreen> createState() =>
      _ExpenseCategoryDetailScreenState();
}

class _ExpenseCategoryDetailScreenState
    extends State<ExpenseCategoryDetailScreen> {
  void _showAddCategoryDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Add Category under ${widget.categoryPath}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
              labelText: 'Category Name', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white),
            onPressed: () async {
              if (!await ActivationHelper.ensureCanModify(context)) return;
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                setState(() {
                  _addChildToPath(widget.categoryPath, name);
                });
                await _saveFinancePrefs();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  void _showEditSubCategoryDialog(String oldSubName) {
    final controller = TextEditingController(text: oldSubName);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Category'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
              labelText: 'Category Name', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white),
            onPressed: () async {
              if (!await ActivationHelper.ensureCanModify(context)) return;
              final newName = controller.text.trim();
              if (newName.isNotEmpty && newName != oldSubName) {
                final oldFull = "${widget.categoryPath} - $oldSubName";
                final newFull = "${widget.categoryPath} - $newName";
                setState(() {
                  _renameChildInPath(widget.categoryPath, oldSubName, newName);
                  for (final p in globalPersons) {
                    for (final e in p.entries) {
                      if (e.category == oldFull) {
                        e.category = newFull;
                        e.title = newFull;
                      } else if (e.category.startsWith("$oldFull -")) {
                        e.category =
                            e.category.replaceFirst(oldFull, newFull);
                        e.title = e.category;
                      }
                    }
                  }
                });
                await _saveFinancePrefs();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _openEntryDialog({FinanceItem? existingItem, String? defaultCategory}) {
    final availablePersons = _getCombinedPersons();
    String selectedExpensePerson = existingItem?.person ??
        (availablePersons.isNotEmpty ? availablePersons.first.name : '');
    String selectedCategory =
        existingItem?.category ?? (defaultCategory ?? widget.categoryPath);
    String selectedWhoPaid =
        availablePersons.isNotEmpty ? availablePersons.first.name : '';
    if (existingItem != null && existingItem.description.contains("Paid by ")) {
      try {
        String payerName =
            existingItem.description.split("Paid by ")[1].split(" | ")[0].trim();
        if (availablePersons.any((p) => p.name == payerName)) {
          selectedWhoPaid = payerName;
        }
      } catch (_) {}
    }
    String selectedAccount = existingItem?.depositAccount ?? 'Cash';
    final dateController = TextEditingController(
      text: existingItem?.date ??
          "${DateTime.now().day.toString().padLeft(2, '0')}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().year}",
    );
    final descController = TextEditingController(
        text: existingItem != null && existingItem.description.contains(" | ")
            ? existingItem.description.split(" | ").last
            : (existingItem?.description ?? ''));
    final amountController = TextEditingController(
        text: existingItem != null ? existingItem.amount.abs().toString() : '');

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final currentPersons = _getCombinedPersons();
            final categoryOptions =
                _collectAllCategoryOptions(ensureInclude: selectedCategory);
            if (!categoryOptions.contains(selectedCategory) &&
                categoryOptions.isNotEmpty) {
              selectedCategory = categoryOptions.first;
            }
            PersonData payerPerson = currentPersons.firstWhere(
              (p) => p.name == selectedWhoPaid,
              orElse: () => currentPersons.isNotEmpty
                  ? currentPersons.first
                  : PersonData(
                      id: '0', name: 'Default', bankAccounts: [], entries: []),
            );
            bool hasBankAccounts = payerPerson.bankAccounts.isNotEmpty;
            List<String> accounts = ['Cash', ...payerPerson.bankAccounts];
            if (!hasBankAccounts || !accounts.contains(selectedAccount)) {
              selectedAccount = 'Cash';
            }
            return AlertDialog(
              title: Text(existingItem == null
                  ? 'New Entry ($selectedCategory)'
                  : 'Edit Entry'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: categoryOptions.contains(selectedCategory)
                          ? selectedCategory
                          : null,
                      decoration: const InputDecoration(
                          labelText: 'Category', border: OutlineInputBorder()),
                      items: categoryOptions
                          .map((cat) => DropdownMenuItem(
                              value: cat,
                              child: Text(cat,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13))))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() {
                            selectedCategory = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: currentPersons
                              .any((p) => p.name == selectedExpensePerson)
                          ? selectedExpensePerson
                          : (currentPersons.isNotEmpty
                              ? currentPersons.first.name
                              : null),
                      decoration: const InputDecoration(
                          labelText: 'Expense Person',
                          border: OutlineInputBorder()),
                      items: currentPersons
                          .map((p) => DropdownMenuItem(
                              value: p.name, child: Text(p.name)))
                          .toList(),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val != null) selectedExpensePerson = val;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: currentPersons
                              .any((p) => p.name == selectedWhoPaid)
                          ? selectedWhoPaid
                          : (currentPersons.isNotEmpty
                              ? currentPersons.first.name
                              : null),
                      decoration: const InputDecoration(
                          labelText: 'Who Paid',
                          border: OutlineInputBorder()),
                      items: currentPersons
                          .map((p) => DropdownMenuItem(
                              value: p.name, child: Text(p.name)))
                          .toList(),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val != null) {
                            selectedWhoPaid = val;
                            selectedAccount = 'Cash';
                          }
                        });
                      },
                    ),
                    if (hasBankAccounts) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: selectedAccount,
                        decoration: const InputDecoration(
                            labelText: 'Account / Cash',
                            border: OutlineInputBorder()),
                        items: accounts
                            .map((a) =>
                                DropdownMenuItem(value: a, child: Text(a)))
                            .toList(),
                        onChanged: (val) =>
                            setDialogState(() => selectedAccount = val!),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                        controller: dateController,
                        decoration: const InputDecoration(
                            labelText: 'Date (dd-mm-yyyy)',
                            border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(
                        controller: descController,
                        decoration: const InputDecoration(
                            labelText: 'Description',
                            border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(
                        controller: amountController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Amount (₹)',
                            border: OutlineInputBorder())),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      foregroundColor: Colors.white),
                  onPressed: () async {
                    if (!await ActivationHelper.ensureCanModify(context)) return;
                    if (amountController.text.trim().isNotEmpty &&
                        selectedWhoPaid.isNotEmpty &&
                        selectedExpensePerson.isNotEmpty &&
                        selectedCategory.trim().isNotEmpty) {
                      double amt =
                          double.tryParse(amountController.text.trim()) ?? 0.0;
                      final targetCat = selectedCategory.trim();
                      setState(() {
                        if (existingItem != null) {
                          for (var p in globalPersons) {
                            p.entries.removeWhere((e) => e.id == existingItem.id);
                          }
                        }
                        String uniqueId =
                            existingItem?.id ?? DateTime.now().toString();
                        PersonData payerTarget = globalPersons.firstWhere(
                          (p) => p.name == selectedWhoPaid,
                          orElse: () {
                            final created = PersonData(
                              id: DateTime.now().toString(),
                              name: selectedWhoPaid,
                              bankAccounts: [],
                              entries: [],
                            );
                            globalPersons.add(created);
                            return created;
                          },
                        );
                        payerTarget.entries.add(
                          FinanceItem(
                            id: uniqueId,
                            title: targetCat,
                            amount: -amt.abs(),
                            person: selectedExpensePerson,
                            category: targetCat,
                            depositAccount:
                                hasBankAccounts ? selectedAccount : 'Cash',
                            date: dateController.text.trim(),
                            description:
                                "Paid by $selectedWhoPaid | ${descController.text.trim()}",
                          ),
                        );
                      });
                      await _saveFinancePrefs();
                      if (context.mounted) Navigator.pop(context);
                      setState(() {});
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final childCategories = _getChildrenForPath(widget.categoryPath);
    List<FinanceItem> levelEntries = [];
    for (var p in globalPersons) {
      for (var e in p.entries) {
        if (_isFinanceExpenseEntry(e) &&
            _isFinanceDateInRange(
                e.date, widget.fromDateStr, widget.toDateStr)) {
          if (e.category == widget.categoryPath ||
              e.category.startsWith("${widget.categoryPath} -")) {
            levelEntries.add(e);
          }
        }
      }
    }
    Map<String, List<FinanceItem>> personsMap = {};
    for (var entry in levelEntries) {
      String personName = entry.person.isEmpty ? 'General' : entry.person;
      personsMap.putIfAbsent(personName, () => []).add(entry);
    }
    double levelTotal =
        levelEntries.fold(0.0, (sum, item) => sum + item.amount.abs());

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.categoryPath,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.red.shade700,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              elevation: 2,
              color: Colors.red.shade50,
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total (${widget.categoryPath}):',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800)),
                    Text('₹${levelTotal.toStringAsFixed(2)}',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                OutlinedButton.icon(
                  onPressed: _showAddCategoryDialog,
                  icon: const Icon(Icons.create_new_folder, size: 16),
                  label: const Text('Add Category',
                      style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red.shade800,
                      side: BorderSide(color: Colors.red.shade700),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6)),
                ),
                ElevatedButton.icon(
                  onPressed: () =>
                      _openEntryDialog(defaultCategory: widget.categoryPath),
                  icon: const Icon(Icons.add_card, size: 16),
                  label:
                      const Text('New Entry', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6)),
                ),
              ],
            ),
            if (childCategories.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Categories',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              ...childCategories.map((subName) {
                final nextPath = "${widget.categoryPath} - $subName";
                double subTotal = 0;
                for (var p in globalPersons) {
                  for (var e in p.entries) {
                    if (_isFinanceExpenseEntry(e) &&
                        _isFinanceDateInRange(
                            e.date, widget.fromDateStr, widget.toDateStr) &&
                        (e.category == nextPath ||
                            e.category.startsWith("$nextPath -"))) {
                      subTotal += e.amount.abs();
                    }
                  }
                }
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: const CircleAvatar(
                        backgroundColor: Colors.red,
                        radius: 14,
                        child: Icon(Icons.folder_open,
                            color: Colors.white, size: 15)),
                    title: Text(subName,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13)),
                    subtitle: Text('Total: ₹${subTotal.toStringAsFixed(2)}',
                        style: const TextStyle(fontSize: 11)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => _showEditSubCategoryDialog(subName),
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(Icons.edit,
                                size: 16, color: Colors.blue),
                          ),
                        ),
                        InkWell(
                          onTap: () async {
                            if (!await ActivationHelper.ensureCanModify(context))
                              return;
                            final ok = await _confirmDeleteDialog(
                                context,
                                'Confirm Delete',
                                'Delete "$subName" under ${widget.categoryPath}?');
                            if (!ok) return;
                            setState(() {
                              _removeChildFromPath(
                                  widget.categoryPath, subName);
                            });
                            await _saveFinancePrefs();
                          },
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(Icons.delete,
                                size: 16, color: Colors.red),
                          ),
                        ),
                        const Icon(Icons.arrow_forward_ios,
                            size: 13, color: Colors.grey),
                      ],
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => ExpenseCategoryDetailScreen(
                            categoryData: widget.categoryData,
                            categoryPath: nextPath,
                            fromDateStr: widget.fromDateStr,
                            toDateStr: widget.toDateStr,
                          ),
                        ),
                      ).then((_) async {
                        await _saveFinancePrefs();
                        setState(() {});
                      });
                    },
                  ),
                );
              }),
            ],
            const SizedBox(height: 6),
            Expanded(
              child: personsMap.isEmpty
                  ? const Center(
                      child: Text(
                          'Tap Add Category or New Entry to record expenses.'))
                  : ListView(
                      children: personsMap.entries.map((entryGroup) {
                        String personName = entryGroup.key;
                        List<FinanceItem> entries = entryGroup.value;
                        double personTotal = entries.fold(
                            0.0, (sum, e) => sum + e.amount.abs());
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            leading: const CircleAvatar(
                                backgroundColor: Colors.red,
                                radius: 16,
                                child: Icon(Icons.person,
                                    color: Colors.white, size: 18)),
                            title: Text(personName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14)),
                            subtitle: Text(
                                'Entries: ${entries.length} | Total: ₹${personTotal.toStringAsFixed(2)}',
                                style: const TextStyle(fontSize: 11)),
                            trailing: const Icon(Icons.arrow_forward_ios,
                                size: 14, color: Colors.grey),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      CategoryPersonEntriesScreen(
                                    categoryName: widget.categoryPath,
                                    personName: personName,
                                    fromDateStr: widget.fromDateStr,
                                    toDateStr: widget.toDateStr,
                                  ),
                                ),
                              ).then((_) {
                                setState(() {});
                              });
                            },
                          ),
                        );
                      }).toList(),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Category Person Entries Screen ---
class CategoryPersonEntriesScreen extends StatefulWidget {
  final String categoryName;
  final String personName;
  final String? fromDateStr;
  final String? toDateStr;
  const CategoryPersonEntriesScreen(
      {super.key,
      required this.categoryName,
      required this.personName,
      this.fromDateStr,
      this.toDateStr});
  @override
  State<CategoryPersonEntriesScreen> createState() =>
      _CategoryPersonEntriesScreenState();
}

class _CategoryPersonEntriesScreenState
    extends State<CategoryPersonEntriesScreen> {
  void _openEditDialog(FinanceItem entry) {
    final availablePersons = _getCombinedPersons();
    String selectedExpensePerson = entry.person;
    String selectedCategoryName = entry.category;
    String selectedWhoPaid = widget.personName;
    if (entry.description.contains("Paid by ")) {
      try {
        String payerName =
            entry.description.split("Paid by ")[1].split(" | ")[0].trim();
        if (availablePersons.any((p) => p.name == payerName)) {
          selectedWhoPaid = payerName;
        }
      } catch (_) {}
    }
    String selectedAccount = entry.depositAccount;
    final dateController = TextEditingController(text: entry.date);
    final descController = TextEditingController(
        text: entry.description.contains(" | ")
            ? entry.description.split(" | ").last
            : entry.description);
    final amountController =
        TextEditingController(text: entry.amount.abs().toString());

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final currentPersons = _getCombinedPersons();
            final categoryOptions =
                _collectAllCategoryOptions(ensureInclude: selectedCategoryName);
            if (!categoryOptions.contains(selectedCategoryName) &&
                categoryOptions.isNotEmpty) {
              selectedCategoryName = categoryOptions.first;
            }
            PersonData payerPerson = currentPersons.firstWhere(
              (p) => p.name == selectedWhoPaid,
              orElse: () => currentPersons.isNotEmpty
                  ? currentPersons.first
                  : PersonData(
                      id: '0', name: 'Default', bankAccounts: [], entries: []),
            );
            bool hasBankAccounts = payerPerson.bankAccounts.isNotEmpty;
            List<String> accounts = ['Cash', ...payerPerson.bankAccounts];
            if (!hasBankAccounts || !accounts.contains(selectedAccount)) {
              selectedAccount = 'Cash';
            }
            return AlertDialog(
              title: Text('Edit Entry (${entry.category})'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: categoryOptions.contains(selectedCategoryName)
                          ? selectedCategoryName
                          : null,
                      decoration: const InputDecoration(
                          labelText: 'Category', border: OutlineInputBorder()),
                      items: categoryOptions
                          .map((cat) => DropdownMenuItem(
                              value: cat,
                              child: Text(cat,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13))))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() {
                            selectedCategoryName = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: currentPersons
                              .any((p) => p.name == selectedExpensePerson)
                          ? selectedExpensePerson
                          : (currentPersons.isNotEmpty
                              ? currentPersons.first.name
                              : null),
                      decoration: const InputDecoration(
                          labelText: 'Expense Person',
                          border: OutlineInputBorder()),
                      items: currentPersons
                          .map((p) => DropdownMenuItem(
                              value: p.name, child: Text(p.name)))
                          .toList(),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val != null) selectedExpensePerson = val;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: currentPersons
                              .any((p) => p.name == selectedWhoPaid)
                          ? selectedWhoPaid
                          : (currentPersons.isNotEmpty
                              ? currentPersons.first.name
                              : null),
                      decoration: const InputDecoration(
                          labelText: 'Who Paid',
                          border: OutlineInputBorder()),
                      items: currentPersons
                          .map((p) => DropdownMenuItem(
                              value: p.name, child: Text(p.name)))
                          .toList(),
                      onChanged: (val) {
                        setDialogState(() {
                          if (val != null) {
                            selectedWhoPaid = val;
                            selectedAccount = 'Cash';
                          }
                        });
                      },
                    ),
                    if (hasBankAccounts) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: selectedAccount,
                        decoration: const InputDecoration(
                            labelText: 'Account / Cash',
                            border: OutlineInputBorder()),
                        items: accounts
                            .map((a) =>
                                DropdownMenuItem(value: a, child: Text(a)))
                            .toList(),
                        onChanged: (val) =>
                            setDialogState(() => selectedAccount = val!),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                        controller: dateController,
                        decoration: const InputDecoration(
                            labelText: 'Date (dd-mm-yyyy)',
                            border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(
                        controller: descController,
                        decoration: const InputDecoration(
                            labelText: 'Description',
                            border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(
                        controller: amountController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Amount (₹)',
                            border: OutlineInputBorder())),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      foregroundColor: Colors.white),
                  onPressed: () async {
                    if (!await ActivationHelper.ensureCanModify(context)) return;
                    if (amountController.text.trim().isNotEmpty) {
                      double amt =
                          double.tryParse(amountController.text.trim()) ?? 0.0;
                      final targetCat = selectedCategoryName.trim();
                      setState(() {
                        for (var p in globalPersons) {
                          p.entries.removeWhere((e) => e.id == entry.id);
                        }
                        PersonData payerTarget = globalPersons.firstWhere(
                          (p) => p.name == selectedWhoPaid,
                          orElse: () {
                            final created = PersonData(
                              id: DateTime.now().toString(),
                              name: selectedWhoPaid,
                              bankAccounts: [],
                              entries: [],
                            );
                            globalPersons.add(created);
                            return created;
                          },
                        );
                        payerTarget.entries.add(
                          FinanceItem(
                            id: entry.id,
                            title: targetCat,
                            amount: -amt.abs(),
                            person: selectedExpensePerson,
                            category: targetCat,
                            depositAccount:
                                hasBankAccounts ? selectedAccount : 'Cash',
                            date: dateController.text.trim(),
                            description:
                                "Paid by $selectedWhoPaid | ${descController.text.trim()}",
                          ),
                        );
                      });
                      await _saveFinancePrefs();
                      if (context.mounted) Navigator.pop(context);
                      setState(() {});
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    List<FinanceItem> entries = [];
    for (var p in globalPersons) {
      for (var e in p.entries) {
        if (_isFinanceExpenseEntry(e) &&
            _isFinanceDateInRange(
                e.date, widget.fromDateStr, widget.toDateStr) &&
            e.person == widget.personName) {
          if (e.category == widget.categoryName ||
              e.category.startsWith("${widget.categoryName} -")) {
            entries.add(e);
          }
        }
      }
    }
    double total = entries.fold(0.0, (sum, item) => sum + item.amount.abs());

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.personName} - ${widget.categoryName}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.red.shade700,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            Card(
              elevation: 2,
              color: Colors.red.shade50,
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total Amount:',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800)),
                    Text('₹${total.toStringAsFixed(2)}',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: entries.isEmpty
                  ? const Center(child: Text('No entries found.'))
                  : ListView.builder(
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            leading: const CircleAvatar(
                                backgroundColor: Colors.red,
                                radius: 15,
                                child: Icon(Icons.shopping_cart,
                                    color: Colors.white, size: 16)),
                            title: Text(
                                '${entry.category} - ₹${entry.amount.abs().toStringAsFixed(2)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text(
                                'Account: ${entry.depositAccount} | Date: ${entry.date}${entry.description.isNotEmpty ? ' | Note: ${entry.description}' : ''}',
                                style: const TextStyle(fontSize: 11)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                    onTap: () => _openEditDialog(entry),
                                    child: const Padding(
                                        padding: EdgeInsets.all(4),
                                        child: Icon(Icons.edit,
                                            color: Colors.blue, size: 16))),
                                InkWell(
                                  onTap: () async {
                                    if (!await ActivationHelper.ensureCanModify(
                                        context)) return;
                                    final confirmed =
                                        await _confirmDeleteEntry(
                                            context, entry);
                                    if (!confirmed) return;
                                    setState(() {
                                      for (var p in globalPersons) {
                                        p.entries
                                            .removeWhere((e) => e.id == entry.id);
                                      }
                                    });
                                    await _saveFinancePrefs();
                                  },
                                  child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(Icons.delete,
                                          color: Colors.red, size: 16)),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- Person Detail Screen ---
class ExpensePersonDetailScreen extends StatefulWidget {
  final PersonData person;
  final String? fromDateStr;
  final String? toDateStr;
  const ExpensePersonDetailScreen(
      {super.key, required this.person, this.fromDateStr, this.toDateStr});
  @override
  State<ExpensePersonDetailScreen> createState() =>
      _ExpensePersonDetailScreenState();
}

class _ExpensePersonDetailScreenState extends State<ExpensePersonDetailScreen> {
  void _showAddBankDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Add Bank Account for ${widget.person.name}'),
        content: TextField(
            controller: controller,
            decoration: const InputDecoration(
                labelText: 'Bank Name', border: OutlineInputBorder())),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white),
            onPressed: () async {
              if (!await ActivationHelper.ensureCanModify(context)) return;
              if (controller.text.trim().isNotEmpty) {
                setState(() {
                  if (!globalPersons.contains(widget.person)) {
                    globalPersons.add(widget.person);
                  }
                  widget.person.bankAccounts.add(controller.text.trim());
                });
                await _saveFinancePrefs();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('Save'),
          )
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    List<FinanceItem> displayExpenseEntries = [];
    for (var p in globalPersons) {
      for (var e in p.entries) {
        if (_isFinanceExpenseEntry(e) &&
            _isFinanceDateInRange(
                e.date, widget.fromDateStr, widget.toDateStr) &&
            e.person == widget.person.name) {
          displayExpenseEntries.add(e);
        }
      }
    }
    Map<String, List<FinanceItem>> categoriesMap = {};
    for (var entry in displayExpenseEntries) {
      String baseCat = entry.category.split(' - ')[0];
      categoriesMap.putIfAbsent(baseCat, () => []).add(entry);
    }
    double personTotalExpense =
        displayExpenseEntries.fold(0.0, (sum, item) => sum + item.amount.abs());

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.person.name}\'s Categories',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.red.shade700,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              elevation: 2,
              color: Colors.red.shade50,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total Expenses (${widget.person.name}):',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800)),
                    Text('₹${personTotalExpense.toStringAsFixed(2)}',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                    child: Text(
                        'Bank Accounts: ${widget.person.bankAccounts.isEmpty ? "Cash Only" : widget.person.bankAccounts.join(", ")}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 11),
                        overflow: TextOverflow.ellipsis)),
                ElevatedButton.icon(
                  onPressed: _showAddBankDialog,
                  icon: const Icon(Icons.account_balance, size: 12),
                  label:
                      const Text('Add Bank', style: TextStyle(fontSize: 11)),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('Categories',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Expanded(
              child: categoriesMap.isEmpty
                  ? const Center(child: Text('No expense categories found.'))
                  : ListView(
                      children: categoriesMap.entries.map((catGroup) {
                        String catName = catGroup.key;
                        List<FinanceItem> entries = catGroup.value;
                        double catTotal = entries.fold(
                            0.0, (sum, e) => sum + e.amount.abs());
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            leading: const CircleAvatar(
                                backgroundColor: Colors.red,
                                radius: 16,
                                child: Icon(Icons.shopping_cart,
                                    color: Colors.white, size: 18)),
                            title: Text(catName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14)),
                            subtitle: Text(
                                'Entries: ${entries.length} | Total: ₹${catTotal.toStringAsFixed(2)}',
                                style: const TextStyle(fontSize: 11)),
                            trailing: const Icon(Icons.arrow_forward_ios,
                                size: 14, color: Colors.grey),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      CategoryPersonEntriesScreen(
                                    categoryName: catName,
                                    personName: widget.person.name,
                                    fromDateStr: widget.fromDateStr,
                                    toDateStr: widget.toDateStr,
                                  ),
                                ),
                              ).then((_) {
                                setState(() {});
                              });
                            },
                          ),
                        );
                      }).toList(),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}