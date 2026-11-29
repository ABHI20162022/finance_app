import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// --- Payment History Model ---
class PaymentRecord {
  String id;
  double amountPaid;
  String paymentDate; // dd-mm-yyyy
  String note;
  String expenseForPerson; // Karchu evaridi
  String paidBy; // Pay chesindi evaru
  String paidFromAccount; // Ye account nundi

  PaymentRecord({
    required this.id,
    required this.amountPaid,
    required this.paymentDate,
    this.note = '',
    required this.expenseForPerson,
    required this.paidBy,
    required this.paidFromAccount,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'amountPaid': amountPaid,
        'paymentDate': paymentDate,
        'note': note,
        'expenseForPerson': expenseForPerson,
        'paidBy': paidBy,
        'paidFromAccount': paidFromAccount,
      };

  factory PaymentRecord.fromJson(Map<String, dynamic> json) => PaymentRecord(
        id: json['id']?.toString() ?? '',
        amountPaid: (json['amountPaid'] as num?)?.toDouble() ?? 0.0,
        paymentDate: json['paymentDate']?.toString() ?? '',
        note: json['note']?.toString() ?? '',
        expenseForPerson: json['expenseForPerson']?.toString() ?? '',
        paidBy: json['paidBy']?.toString() ?? '',
        paidFromAccount: json['paidFromAccount']?.toString() ?? 'Cash',
      );
}

// --- Specific Fee / Expense / Item Model ---
class FeeItem {
  String id;
  String feeTitle;
  double totalAmount;
  List<PaymentRecord> paymentHistory;

  FeeItem({
    required this.id,
    required this.feeTitle,
    required this.totalAmount,
    List<PaymentRecord>? paymentHistory,
  }) : paymentHistory = paymentHistory ?? [];

  double get totalPaid {
    return paymentHistory.fold(0.0, (sum, item) => sum + item.amountPaid);
  }

  double get remainingAmount {
    if (totalAmount <= 0) return 0;
    double rem = totalAmount - totalPaid;
    return rem < 0 ? 0 : rem;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'feeTitle': feeTitle,
        'totalAmount': totalAmount,
        'paymentHistory': paymentHistory.map((p) => p.toJson()).toList(),
      };

  factory FeeItem.fromJson(Map<String, dynamic> json) => FeeItem(
        id: json['id']?.toString() ?? '',
        feeTitle: json['feeTitle']?.toString() ?? '',
        totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0.0,
        paymentHistory: (json['paymentHistory'] as List? ?? [])
            .map((p) => PaymentRecord.fromJson(Map<String, dynamic>.from(p)))
            .toList(),
      );
}

// --- Person / Profile Model ---
class PersonProfile {
  String id;
  String personName;
  List<FeeItem> feeList;

  PersonProfile({
    required this.id,
    required this.personName,
    List<FeeItem>? feeList,
  }) : feeList = feeList ?? [];

  double get totalAmount {
    return feeList.fold(0.0, (sum, item) => sum + item.totalAmount);
  }

  double get totalPaid {
    return feeList.fold(0.0, (sum, item) => sum + item.totalPaid);
  }

  double get remainingAmount {
    return feeList.fold(0.0, (sum, item) => sum + item.remainingAmount);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'personName': personName,
        'feeList': feeList.map((f) => f.toJson()).toList(),
      };

  factory PersonProfile.fromJson(Map<String, dynamic> json) => PersonProfile(
        id: json['id']?.toString() ?? '',
        personName: json['personName']?.toString() ?? '',
        feeList: (json['feeList'] as List? ?? [])
            .map((f) => FeeItem.fromJson(Map<String, dynamic>.from(f)))
            .toList(),
      );
}

// --- Local Storage Helpers ---
const String _kFixedExpensesStorageKey = 'saved_fixed_expenses_persons_v1';

Future<void> saveFixedExpensesToPrefs(List<PersonProfile> persons) async {
  final prefs = await SharedPreferences.getInstance();
  final encoded = jsonEncode(persons.map((p) => p.toJson()).toList());
  await prefs.setString(_kFixedExpensesStorageKey, encoded);
}

Future<List<PersonProfile>> loadFixedExpensesFromPrefs() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_kFixedExpensesStorageKey);
  if (raw == null || raw.isEmpty) return [];
  try {
    final List<dynamic> decoded = jsonDecode(raw);
    return decoded
        .map((item) => PersonProfile.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  } catch (_) {
    return [];
  }
}

class FixedExpensesScreen extends StatefulWidget {
  const FixedExpensesScreen({super.key});

  @override
  State<FixedExpensesScreen> createState() => _FixedExpensesScreenState();
}

class _FixedExpensesScreenState extends State<FixedExpensesScreen> {
  final List<PersonProfile> personsList = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSavedData();
  }

  Future<void> _loadSavedData() async {
    final loaded = await loadFixedExpensesFromPrefs();
    if (!mounted) return;
    setState(() {
      personsList
        ..clear()
        ..addAll(loaded);
      _isLoading = false;
    });
  }

  Future<void> _persistChanges() async {
    await saveFixedExpensesToPrefs(personsList);
  }

  void _showPersonDialog({PersonProfile? existingPerson}) {
    final TextEditingController nameController = TextEditingController(
      text: existingPerson?.personName ?? '',
    );
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(existingPerson == null ? 'Add Profile / Category' : 'Edit Name'),
          content: TextField(
            controller: nameController,
            decoration: const InputDecoration(
              labelText: 'Name (e.g. Snacks / Rahul / Chitti)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (nameController.text.trim().isNotEmpty) {
                  setState(() {
                    if (existingPerson == null) {
                      personsList.add(
                        PersonProfile(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          personName: nameController.text.trim(),
                        ),
                      );
                    } else {
                      existingPerson.personName = nameController.text.trim();
                    }
                  });
                  await _persistChanges();
                  if (context.mounted) Navigator.pop(context);
                }
              },
              child: Text(existingPerson == null ? 'Save' : 'Update'),
            ),
          ],
        );
      },
    );
  }

  // "Do you really want to delete?" message box with OK and Cancel buttons
  void _showDeleteConfirmation({
    required String itemName,
    required Future<void> Function() onDeleteConfirmed,
  }) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete Confirmation'),
          content: Text('Do you really want to delete "$itemName"?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context), // Cancel - delete avvadu
              child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(context); // Close dialog
                await onDeleteConfirmed(); // OK - delete avtundi + save avtundi
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fixed Expenses & Tracker', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.indigo.shade700,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            color: Colors.indigo.shade50,
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo.shade600,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.playlist_add),
                    label: const Text('Add Profile / Category'),
                    onPressed: () => _showPersonDialog(),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : personsList.isEmpty
                    ? const Center(
                        child: Text(
                          'No profiles added yet.\nClick "Add Profile" to begin.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: personsList.length,
                        itemBuilder: (context, index) {
                          final person = personsList[index];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            elevation: 3,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              leading: CircleAvatar(
                                radius: 24,
                                backgroundColor: Colors.indigo.shade100,
                                child: Icon(Icons.account_balance_wallet, color: Colors.indigo.shade800),
                              ),
                              title: Text(
                                person.personName,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 6.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Items Count: ${person.feeList.length}',
                                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Text(
                                          'Total Paid: ₹${person.totalPaid.toStringAsFixed(0)}',
                                          style: const TextStyle(
                                            fontSize: 13,
                                            color: Colors.green,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.edit, color: Colors.blue, size: 20),
                                    onPressed: () => _showPersonDialog(existingPerson: person),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                    onPressed: () {
                                      _showDeleteConfirmation(
                                        itemName: person.personName,
                                        onDeleteConfirmed: () async {
                                          setState(() {
                                            personsList.removeAt(index);
                                          });
                                          await _persistChanges();
                                        },
                                      );
                                    },
                                  ),
                                  const Icon(Icons.arrow_forward_ios, size: 16),
                                ],
                              ),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => PersonFeesDetailScreen(
                                      person: person,
                                      allPersons: personsList,
                                      showDeleteConfirmation: _showDeleteConfirmation,
                                      onStateChanged: () async {
                                        await _persistChanges();
                                        if (mounted) setState(() {});
                                      },
                                    ),
                                  ),
                                );
                              },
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

// -------------------------------------------------------------
// Detail Screen
// -------------------------------------------------------------
class PersonFeesDetailScreen extends StatefulWidget {
  final PersonProfile person;
  final List<PersonProfile> allPersons;
  final void Function({
    required String itemName,
    required Future<void> Function() onDeleteConfirmed,
  }) showDeleteConfirmation;
  final Future<void> Function() onStateChanged;

  const PersonFeesDetailScreen({
    super.key,
    required this.person,
    required this.allPersons,
    required this.showDeleteConfirmation,
    required this.onStateChanged,
  });

  @override
  State<PersonFeesDetailScreen> createState() => _PersonFeesDetailScreenState();
}

class _PersonFeesDetailScreenState extends State<PersonFeesDetailScreen> {
  void _showFeeDialog({FeeItem? existingFee}) {
    final TextEditingController titleController = TextEditingController(
      text: existingFee?.feeTitle ?? '',
    );
    final TextEditingController totalAmountController = TextEditingController(
      text: existingFee?.totalAmount != null && existingFee!.totalAmount > 0
          ? existingFee.totalAmount.toStringAsFixed(0)
          : '',
    );
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(existingFee == null ? 'Add Sub-Item / Expense Title' : 'Edit Details'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title (e.g., Evening Snacks / Monthly Chitti)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: totalAmountController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Total Amount (Optional / Put 0)',
                    hintText: 'e.g. 500 or leave 0',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (titleController.text.trim().isNotEmpty) {
                  double total = double.tryParse(totalAmountController.text.trim()) ?? 0.0;
                  setState(() {
                    if (existingFee == null) {
                      widget.person.feeList.add(
                        FeeItem(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          feeTitle: titleController.text.trim(),
                          totalAmount: total,
                        ),
                      );
                    } else {
                      existingFee.feeTitle = titleController.text.trim();
                      existingFee.totalAmount = total;
                    }
                  });
                  await widget.onStateChanged();
                  if (context.mounted) Navigator.pop(context);
                }
              },
              child: Text(existingFee == null ? 'Save' : 'Update'),
            ),
          ],
        );
      },
    );
  }

  void _showAddPaymentDialog(FeeItem item) {
    final TextEditingController amountController = TextEditingController();
    final TextEditingController dateController = TextEditingController(text: _getTodayDateString());
    final TextEditingController noteController = TextEditingController();

    List<String> namesList = widget.allPersons.isNotEmpty
        ? widget.allPersons.map((p) => p.personName).toList()
        : [widget.person.personName];

    String selectedExpenseFor = widget.person.personName;
    String selectedPaidBy = widget.person.personName;
    String selectedAccount = 'Cash';
    final List<String> accountOptions = ['Cash', 'Bank Account', 'UPI / GooglePay', 'Credit Card'];

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text('Pay / Expense - ${item.feeTitle}'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: namesList.contains(selectedExpenseFor) ? selectedExpenseFor : namesList.first,
                      decoration: const InputDecoration(
                        labelText: 'Expense For (Person / Category)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: namesList.map((String name) {
                        return DropdownMenuItem<String>(
                          value: name,
                          child: Text(name),
                        );
                      }).toList(),
                      onChanged: (String? val) {
                        if (val != null) {
                          setDialogState(() {
                            selectedExpenseFor = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: namesList.contains(selectedPaidBy) ? selectedPaidBy : namesList.first,
                      decoration: const InputDecoration(
                        labelText: 'Paid By (Evaru icharu?)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: namesList.map((String name) {
                        return DropdownMenuItem<String>(
                          value: name,
                          child: Text(name),
                        );
                      }).toList(),
                      onChanged: (String? val) {
                        if (val != null) {
                          setDialogState(() {
                            selectedPaidBy = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: selectedAccount,
                      decoration: const InputDecoration(
                        labelText: 'Paid From Account',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: accountOptions.map((String acc) {
                        return DropdownMenuItem<String>(
                          value: acc,
                          child: Text(acc),
                        );
                      }).toList(),
                      onChanged: (String? val) {
                        if (val != null) {
                          setDialogState(() {
                            selectedAccount = val;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Amount (₹)',
                        hintText: 'e.g. 150',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: dateController,
                      decoration: const InputDecoration(
                        labelText: 'Date (dd-mm-yyyy)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteController,
                      decoration: const InputDecoration(
                        labelText: 'Note / Description',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    double paidAmt = double.tryParse(amountController.text.trim()) ?? 0.0;
                    if (paidAmt > 0) {
                      setState(() {
                        item.paymentHistory.add(
                          PaymentRecord(
                            id: DateTime.now().millisecondsSinceEpoch.toString(),
                            amountPaid: paidAmt,
                            paymentDate: dateController.text.trim(),
                            note: noteController.text.trim(),
                            expenseForPerson: selectedExpenseFor,
                            paidBy: selectedPaidBy,
                            paidFromAccount: selectedAccount,
                          ),
                        );
                      });
                      await widget.onStateChanged();
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                  child: const Text('Save Entry'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _getTodayDateString() {
    DateTime now = DateTime.now();
    return "${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year}";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.person.personName} - Details'),
        backgroundColor: Colors.indigo.shade700,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            color: Colors.indigo.shade50,
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo.shade600,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Add Item / Sub-Expense'),
                    onPressed: () => _showFeeDialog(),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: widget.person.feeList.isEmpty
                ? const Center(
                    child: Text(
                      'No items added here yet.\nClick above to create one.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: widget.person.feeList.length,
                    itemBuilder: (context, index) {
                      final item = widget.person.feeList[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        elevation: 3,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        child: Padding(
                          padding: const EdgeInsets.all(12.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    item.feeTitle,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.indigo,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.edit, color: Colors.blue, size: 20),
                                        onPressed: () => _showFeeDialog(existingFee: item),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                        onPressed: () {
                                          widget.showDeleteConfirmation(
                                            itemName: item.feeTitle,
                                            onDeleteConfirmed: () async {
                                              setState(() {
                                                widget.person.feeList.removeAt(index);
                                              });
                                              await widget.onStateChanged();
                                            },
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const Divider(),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceAround,
                                children: [
                                  Column(
                                    children: [
                                      const Text('Total Entries', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${item.paymentHistory.length} Times',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.black87,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Column(
                                    children: [
                                      const Text('Total Amount', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                      const SizedBox(height: 2),
                                      Text(
                                        '₹${item.totalPaid.toStringAsFixed(0)}',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.green,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  TextButton.icon(
                                    icon: const Icon(Icons.history, size: 18),
                                    label: Text('History (${item.paymentHistory.length})'),
                                    onPressed: () => _showHistoryBottomSheet(item),
                                  ),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.green,
                                      foregroundColor: Colors.white,
                                    ),
                                    icon: const Icon(Icons.payment, size: 18),
                                    label: const Text('Add Payment'),
                                    onPressed: () => _showAddPaymentDialog(item),
                                  ),
                                ],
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
    );
  }

  void _showHistoryBottomSheet(FeeItem item) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'History - ${item.feeTitle}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.indigo,
                    ),
                  ),
                  const Divider(),
                  item.paymentHistory.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(20.0),
                          child: Center(child: Text('No entries recorded yet.')),
                        )
                      : Expanded(
                          child: ListView.builder(
                            itemCount: item.paymentHistory.length,
                            itemBuilder: (context, idx) {
                              final pay = item.paymentHistory[idx];
                              return ListTile(
                                leading: const CircleAvatar(
                                  backgroundColor: Colors.greenAccent,
                                  child: Icon(Icons.receipt, color: Colors.green),
                                ),
                                title: Text(
                                  '₹${pay.amountPaid.toStringAsFixed(0)} | Paid by: ${pay.paidBy}',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                subtitle: Text(
                                  'Expense For: ${pay.expenseForPerson} | Acc: ${pay.paidFromAccount}\nDate: ${pay.paymentDate} ${pay.note.isNotEmpty ? '| ${pay.note}' : ''}',
                                ),
                                isThreeLine: true,
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete, color: Colors.red, size: 18),
                                  onPressed: () {
                                    widget.showDeleteConfirmation(
                                      itemName: '₹${pay.amountPaid} payment',
                                      onDeleteConfirmed: () async {
                                        setState(() {
                                          item.paymentHistory.removeAt(idx);
                                        });
                                        setSheetState(() {});
                                        await widget.onStateChanged();
                                      },
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                        ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}