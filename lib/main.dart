import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/finance_model.dart';
import 'screens/income_screen.dart';
import 'screens/expence_screen.dart';
import 'screens/shopping_screen.dart';
import 'screens/assets_liabilities_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/reminders_info_screen.dart';
import 'screens/fixed_expenses_screen.dart';
import 'screens/activation_screen.dart';
import 'utils/backup_helper.dart';

const String adminPhoneNumber = "8985498085";
const String _pinStorageKey = "user_login_pin_6digit";
const String _secQ1StorageKey = "user_security_q1_ans";
const String _secQ2StorageKey = "user_security_q2_ans";

const String _securityQuestion1 = "Security Question 1: What is your favorite place?";
const String _securityQuestion2 = "Security Question 2: What is your first school / pet name?";

String? startupErrorMessage;

bool get _isMobileDevice {
  if (kIsWeb) return false;
  return Platform.isAndroid || Platform.isIOS;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await loadFinanceDataFromPrefs();
  } catch (e) {
    startupErrorMessage = "Finance load error: $e";
  }

  try {
    await loadAllAssetsLoansData();
  } catch (e) {
    startupErrorMessage = (startupErrorMessage == null)
        ? "Assets/Loans load error: $e"
        : "$startupErrorMessage\nAssets/Loans load error: $e";
  }

  bool isAllowed = false;
  try {
    isAllowed = await checkAppAccessPermission();
  } catch (e) {
    startupErrorMessage = (startupErrorMessage == null)
        ? "Permission check error: $e"
        : "$startupErrorMessage\nPermission check error: $e";
  }

  runApp(FinanceApp(isAllowed: isAllowed));
}

Future<bool> checkAppAccessPermission() async {
  // Laptop / Desktop / Web లో రన్ చేస్తే login / activation అడగకుండా నేరుగా allow చేస్తుంది
  if (!_isMobileDevice) {
    return true;
  }

  final prefs = await SharedPreferences.getInstance();

  String? savedPhone = prefs.getString('user_phone');
  if (savedPhone == adminPhoneNumber) {
    return true;
  }

  bool isActivated = prefs.getBool('is_activated') ?? false;
  if (!isActivated) return false;

  String? expiryStr = prefs.getString('app_expiry_date');
  if (expiryStr == null) return false;

  try {
    int day = int.parse(expiryStr.substring(0, 2));
    int month = int.parse(expiryStr.substring(2, 4));
    int year = int.parse(expiryStr.substring(4, 8));
    DateTime expiryDate = DateTime(year, month, day, 23, 59, 59);

    DateTime now = DateTime.now();
    if (now.isBefore(expiryDate)) {
      return true;
    } else {
      return false;
    }
  } catch (e) {
    return false;
  }
}

class FinanceApp extends StatelessWidget {
  final bool isAllowed;
  const FinanceApp({super.key, required this.isAllowed});

  Widget _resolvePostLoginHome() {
    return isAllowed ? const MainDashboardScreen() : const ActivationScreen();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Personal Finance Dashboard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.green,
        useMaterial3: true,
      ),
      // Mobile లో మాత్రమే ముందుగా Login form చూపిస్తుంది; Laptop లో నేరుగా home ఓపెన్ అవుతుంది
      home: _isMobileDevice
          ? MobilePinLoginScreen(nextScreen: _resolvePostLoginHome())
          : _resolvePostLoginHome(),
    );
  }
}

class MobilePinLoginScreen extends StatefulWidget {
  final Widget nextScreen;
  const MobilePinLoginScreen({super.key, required this.nextScreen});

  @override
  State<MobilePinLoginScreen> createState() => _MobilePinLoginScreenState();
}

class _MobilePinLoginScreenState extends State<MobilePinLoginScreen> {
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _confirmPinController = TextEditingController();
  final TextEditingController _ans1Controller = TextEditingController();
  final TextEditingController _ans2Controller = TextEditingController();

  bool _isLoading = true;
  bool _hasExistingPin = false;
  bool _isRecoveringPin = false;
  bool _obscurePin = true;
  String? _errorText;

  String _savedAns1 = "";
  String _savedAns2 = "";

  @override
  void initState() {
    super.initState();
    _loadPinAndSecurityState();
  }

  Future<void> _loadPinAndSecurityState() async {
    final prefs = await SharedPreferences.getInstance();
    final savedPin = prefs.getString(_pinStorageKey);
    final ans1 = prefs.getString(_secQ1StorageKey) ?? "";
    final ans2 = prefs.getString(_secQ2StorageKey) ?? "";

    if (!mounted) return;
    setState(() {
      _hasExistingPin =
          savedPin != null && savedPin.length == 6 && ans1.isNotEmpty && ans2.isNotEmpty;
      _savedAns1 = ans1;
      _savedAns2 = ans2;
      _isLoading = false;
      _errorText = null;
    });
  }

  String _normalize(String text) => text.trim().toLowerCase();

  Future<void> _handleSaveNewPinWithQuestions() async {
    final pin = _pinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();
    final ans1 = _normalize(_ans1Controller.text);
    final ans2 = _normalize(_ans2Controller.text);

    if (pin.length != 6 || int.tryParse(pin) == null) {
      setState(() => _errorText = 'Please enter a valid 6-digit numeric PIN.');
      return;
    }
    if (pin != confirmPin) {
      setState(() => _errorText = 'PIN and Confirm PIN do not match.');
      return;
    }
    if (ans1.isEmpty || ans2.isEmpty) {
      setState(() => _errorText = 'Please answer both security questions.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pinStorageKey, pin);
    await prefs.setString(_secQ1StorageKey, ans1);
    await prefs.setString(_secQ2StorageKey, ans2);

    if (!mounted) return;
    setState(() {
      _hasExistingPin = true;
      _isRecoveringPin = false;
      _savedAns1 = ans1;
      _savedAns2 = ans2;
      _errorText = null;
    });
    _goToNextScreen();
  }

  Future<void> _handleLogin() async {
    final pin = _pinController.text.trim();
    if (pin.length != 6 || int.tryParse(pin) == null) {
      setState(() => _errorText = 'Please enter a valid 6-digit numeric PIN.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final savedPin = prefs.getString(_pinStorageKey);

    if (pin == savedPin) {
      if (!mounted) return;
      _goToNextScreen();
    } else {
      setState(() => _errorText = 'Incorrect 6-digit PIN. Please try again.');
    }
  }

  void _startRecoverPin() {
    _pinController.clear();
    _confirmPinController.clear();
    _ans1Controller.clear();
    _ans2Controller.clear();
    setState(() {
      _isRecoveringPin = true;
      _errorText = null;
    });
  }

  Future<void> _handleVerifyQuestionsAndReset() async {
    final ans1 = _normalize(_ans1Controller.text);
    final ans2 = _normalize(_ans2Controller.text);
    final newPin = _pinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    if (ans1 != _savedAns1 || ans2 != _savedAns2) {
      setState(() =>
          _errorText = 'One or both security question answers are incorrect.');
      return;
    }

    if (newPin.length != 6 || int.tryParse(newPin) == null) {
      setState(() => _errorText = 'Enter a valid new 6-digit numeric PIN.');
      return;
    }
    if (newPin != confirmPin) {
      setState(() => _errorText = 'New PIN and Confirm PIN do not match.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pinStorageKey, newPin);

    _pinController.clear();
    _confirmPinController.clear();
    _ans1Controller.clear();
    _ans2Controller.clear();

    if (!mounted) return;
    setState(() {
      _isRecoveringPin = false;
      _hasExistingPin = true;
      _errorText = 'PIN updated successfully! Please login with your new PIN.';
    });
  }

  void _goToNextScreen() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => widget.nextScreen),
    );
  }

  @override
  void dispose() {
    _pinController.dispose();
    _confirmPinController.dispose();
    _ans1Controller.dispose();
    _ans2Controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final bool showSetupForm = !_hasExistingPin;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isRecoveringPin
            ? 'Recover PIN'
            : (showSetupForm ? 'Setup PIN & Security' : 'Login')),
        backgroundColor: Colors.green[700],
        foregroundColor: Colors.white,
        centerTitle: true,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Card(
            elevation: 4,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: Colors.green.withOpacity(0.15),
                    child: Icon(
                      _isRecoveringPin ? Icons.help_outline : Icons.lock,
                      size: 30,
                      color: Colors.green[700],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _isRecoveringPin
                        ? 'Answer 2 Security Questions'
                        : (showSetupForm
                            ? 'Create 6-Digit PIN'
                            : 'Enter 6-Digit PIN'),
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 18),

                  if (!_isRecoveringPin && !showSetupForm) ...[
                    TextField(
                      controller: _pinController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      obscureText: _obscurePin,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        letterSpacing: 8,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: '6-Digit PIN',
                        counterText: '',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePin
                              ? Icons.visibility
                              : Icons.visibility_off),
                          onPressed: () =>
                              setState(() => _obscurePin = !_obscurePin),
                        ),
                      ),
                      onSubmitted: (_) => _handleLogin(),
                    ),
                  ],

                  if (showSetupForm) ...[
                    TextField(
                      controller: _pinController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      obscureText: _obscurePin,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        letterSpacing: 8,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: 'New 6-Digit PIN',
                        counterText: '',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePin
                              ? Icons.visibility
                              : Icons.visibility_off),
                          onPressed: () =>
                              setState(() => _obscurePin = !_obscurePin),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _confirmPinController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      obscureText: _obscurePin,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        letterSpacing: 8,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Confirm 6-Digit PIN',
                        counterText: '',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _ans1Controller,
                      decoration: const InputDecoration(
                        labelText: _securityQuestion1,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _ans2Controller,
                      decoration: const InputDecoration(
                        labelText: _securityQuestion2,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],

                  if (_isRecoveringPin) ...[
                    TextField(
                      controller: _ans1Controller,
                      decoration: const InputDecoration(
                        labelText: _securityQuestion1,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _ans2Controller,
                      decoration: const InputDecoration(
                        labelText: _securityQuestion2,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _pinController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      obscureText: _obscurePin,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        letterSpacing: 8,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: InputDecoration(
                        labelText: 'New 6-Digit PIN',
                        counterText: '',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePin
                              ? Icons.visibility
                              : Icons.visibility_off),
                          onPressed: () =>
                              setState(() => _obscurePin = !_obscurePin),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _confirmPinController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      obscureText: _obscurePin,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        letterSpacing: 8,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Confirm New 6-Digit PIN',
                        counterText: '',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],

                  if (_errorText != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorText!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _errorText!.contains('updated successfully')
                            ? Colors.green.shade800
                            : Colors.red,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],

                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green[700],
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _isRecoveringPin
                          ? _handleVerifyQuestionsAndReset
                          : (showSetupForm
                              ? _handleSaveNewPinWithQuestions
                              : _handleLogin),
                      child: Text(
                        _isRecoveringPin
                            ? 'Verify & Reset PIN'
                            : (showSetupForm ? 'Save PIN & Continue' : 'Login'),
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),

                  if (!_isRecoveringPin && !showSetupForm) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _startRecoverPin,
                      child: const Text('Forgot PIN? Answer Security Questions'),
                    ),
                  ],

                  if (_isRecoveringPin) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => setState(() {
                        _isRecoveringPin = false;
                        _errorText = null;
                      }),
                      child: const Text('Back to Login'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MainDashboardScreen extends StatefulWidget {
  const MainDashboardScreen({super.key});

  @override
  State<MainDashboardScreen> createState() => _MainDashboardScreenState();
}

class _MainDashboardScreenState extends State<MainDashboardScreen> {
  Future<void> _handleDataRestored() async {
    await loadFinanceDataFromPrefs();
    await loadExpenseScreenData();
    await loadIncomeScreenData();
    await loadAllAssetsLoansData();
    if (mounted) {
      setState(() {});
    }
  }

  Widget _buildBackupRestoreSection() {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.teal.shade700,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.backup, size: 18),
            label: const Text('Backup'),
            onPressed: () async {
              try {
                await BackupHelper.exportBackupFile();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Backup JSON ready! Save to Google Drive, WhatsApp, or Files.',
                    ),
                  ),
                );
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Backup failed: $e')),
                );
              }
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.indigo.shade700,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.restore, size: 18),
            label: const Text('Restore'),
            onPressed: () async {
              try {
                final restored = await BackupHelper.importBackupFile();
                if (!restored) return;
                await _handleDataRestored();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Backup restored successfully!'),
                  ),
                );
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Restore failed: $e')),
                );
              }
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
        title: const Text('Personal Finance Dashboard'),
        backgroundColor: Colors.green[700],
        centerTitle: true,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          if (startupErrorMessage != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.amber.shade100,
                border: Border.all(color: Colors.amber.shade800),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                startupErrorMessage!,
                style: const TextStyle(color: Colors.black87, fontSize: 13),
              ),
            ),
          ],
          _buildBackupRestoreSection(),
          const SizedBox(height: 16),
          _buildDashboardCard(
            context,
            title: 'Income Management',
            subtitle: 'Track your earnings, salary and income sources',
            icon: Icons.arrow_downward,
            color: Colors.green,
            destination: const IncomeScreen(),
          ),
          const SizedBox(height: 16),
          _buildDashboardCard(
            context,
            title: 'Expence Tracking',
            subtitle: 'Monitor your daily spending and bills',
            icon: Icons.arrow_upward,
            color: Colors.red,
            destination: const ExpenceScreen(),
          ),
          const SizedBox(height: 16),
          _buildDashboardCard(
            context,
            title: 'Shopping Management',
            subtitle: 'Categories, shops, required lists & bill viewer',
            icon: Icons.shopping_cart,
            color: Colors.orange,
            destination: const ShoppingScreen(),
          ),
          const SizedBox(height: 16),
          _buildDashboardCard(
            context,
            title: 'Assets & Liabilities',
            subtitle: 'Track your properties, savings, loans & net worth',
            icon: Icons.account_balance,
            color: Colors.teal,
            destination: const AssetsLiabilitiesScreen(),
          ),
          const SizedBox(height: 16),
          _buildDashboardCard(
            context,
            title: 'Financial Reports',
            subtitle:
                'View overall income, expenses, net balance & category breakdown',
            icon: Icons.bar_chart,
            color: Colors.blue,
            destination: const ReportsScreen(),
          ),
          const SizedBox(height: 16),
          _buildDashboardCard(
            context,
            title: 'Reminders & General Info',
            subtitle: 'Manage your payment reminders and important notes',
            icon: Icons.notifications_active,
            color: Colors.indigo,
            destination: const RemindersInfoScreen(),
          ),
          const SizedBox(height: 16),
          _buildDashboardCard(
            context,
            title: 'Fixed Expenses & Fees Tracker',
            subtitle:
                'Track school fees, bus fees & remaining balance for children',
            icon: Icons.account_balance_wallet,
            color: Colors.purple,
            destination: const FixedExpensesScreen(),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Widget destination,
  }) {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => destination),
          );
        },
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: color.withOpacity(0.2),
                child: Icon(icon, size: 28, color: color),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios, color: Colors.grey, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}