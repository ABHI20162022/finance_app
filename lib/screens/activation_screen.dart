import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart';

/// Set to true while testing/developing on laptop to bypass activation & expiry checks.
const bool kBypassActivationForDev = false;

/// Admin mobile number.
const String kAdminMobileNumber = '8985498085';

/// Private secret code to unlock Admin access.
const String kAdminSecretCode = 'KOTI_1986=@';

const List<String> kDefaultSecurityQuestions = [
  'What is your favorite childhood nickname?',
  'What is your native village / town name?',
  'What is your first school name?',
  'What is your favorite food item?',
];

class ActivationHelper {
  static const String _keyIsActivated = 'is_activated';
  static const String _keyIsAdmin = 'is_admin_user';
  static const String _keyUserPhone = 'user_phone';
  static const String _keyExpiryDateStr = 'app_expiry_date'; // DDMMYYYY
  static const String _keyActivatedKey = 'offline_activated_key';
  static const String _keySecurityPinPrefix = 'security_login_pin_6_';
  static const String _keySecurityQuestionPrefix = 'security_question_text_';
  static const String _keySecurityAnswerPrefix = 'security_answer_normalized_';
  static const String _keyAdminSecretVerifiedDate =
      'admin_secret_verified_date'; // YYYY-MM-DD

  static String cleanDigits(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  static String normalizeAnswer(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Builds 16-digit offline activation key for 10-digit [phone] and 8-digit [expiryDdmmyyyy].
  /// Example: phone = 8985498085, expiry = 12122026 -> 9152910288204826
  static String buildExpectedOfflineKey(String phone, String expiryDdmmyyyy) {
    final p = cleanDigits(phone);
    final exp = cleanDigits(expiryDdmmyyyy);
    if (p.length != 10 || exp.length != 8) return '';

    final d1 = exp[0];
    final d2 = exp[1];
    final m1 = exp[2];
    final m2 = exp[3];
    final y1 = exp[4];
    final y2 = exp[5];
    final y3 = exp[6];
    final y4 = exp[7];

    final partDd = '${p[1]}$d1${p[3]}$d2';
    final partMm = '${p[5]}$m1${p[7]}$m2';
    final partPrefix = '${p[0]}${p[2]}$y1$y2';
    final partSuffix = '${p[4]}${p[6]}$y3$y4';

    return '$partDd$partMm$partPrefix$partSuffix';
  }

  /// Extracts DDMMYYYY expiry if [enteredKey] matches [phone] and has not expired.
  static String? extractValidExpiryFromKey(String phone, String enteredKey) {
    final p = cleanDigits(phone);
    final cleanEntered = cleanDigits(enteredKey);
    if (p.length != 10 || cleanEntered.length != 16) return null;

    for (int year = DateTime.now().year; year <= 2099; year++) {
      final yyyy = year.toString().padLeft(4, '0');
      for (int month = 1; month <= 12; month++) {
        final mm = month.toString().padLeft(2, '0');
        final daysInMonth = DateTime(year, month + 1, 0).day;
        for (int day = 1; day <= daysInMonth; day++) {
          final dd = day.toString().padLeft(2, '0');
          final expCandidate = '$dd$mm$yyyy';
          final expected = buildExpectedOfflineKey(p, expCandidate);
          if (expected.isNotEmpty && cleanEntered == expected) {
            final dt = parseExpiryDate(expCandidate);
            if (dt != null && !DateTime.now().isAfter(dt)) {
              return expCandidate;
            }
          }
        }
      }
    }
    return null;
  }

  static String _todayDateKey() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static Future<bool> isAdminSecretVerifiedToday() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_keyAdminSecretVerifiedDate) ?? '') ==
        _todayDateKey();
  }

  static Future<void> markAdminSecretVerifiedToday() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAdminSecretVerifiedDate, _todayDateKey());
  }

  static Future<void> resetAdminSecretVerificationToday() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyAdminSecretVerifiedDate);
  }

  /// Ensures secret code is asked at most once per calendar day.
  static Future<bool> ensureAdminSecretVerifiedOncePerDay(
    BuildContext context,
  ) async {
    if (await isAdminSecretVerifiedToday()) {
      return true;
    }
    if (!context.mounted) return false;
    return promptAdminSecretCode(context);
  }

  static bool isAdminPhone(String phone) {
    final p = cleanDigits(phone);
    final a = cleanDigits(kAdminMobileNumber);
    return a.length == 10 && p == a;
  }

  static Future<void> activateAdminLocally(String phone) async {
    final cleanPhone = cleanDigits(phone);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserPhone, cleanPhone);
    await prefs.setBool(_keyIsAdmin, true);
    await prefs.setBool(_keyIsActivated, true);
  }

  static Future<void> clearAdminFlagForPhone(String phone) async {
    final cleanPhone = cleanDigits(phone);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserPhone, cleanPhone);
    if (!isAdminPhone(cleanPhone)) {
      await prefs.setBool(_keyIsAdmin, false);
    }
  }

  static Future<void> saveUserPhone(String phone) async {
    final cleanPhone = cleanDigits(phone);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserPhone, cleanPhone);
    if (!isAdminPhone(cleanPhone)) {
      await prefs.setBool(_keyIsAdmin, false);
    }
  }

  static Future<String> getSavedSecurityPinForPhone(String phone) async {
    final p = cleanDigits(phone);
    if (p.length != 10) return '';
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_keySecurityPinPrefix$p') ?? '';
  }

  static Future<void> saveSecurityPinForPhone(String phone, String pin) async {
    final p = cleanDigits(phone);
    final cleanPin = cleanDigits(pin);
    if (p.length != 10) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keySecurityPinPrefix$p', cleanPin);
  }

  static Future<String> getSavedSecurityQuestionForPhone(String phone) async {
    final p = cleanDigits(phone);
    if (p.length != 10) return '';
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_keySecurityQuestionPrefix$p') ?? '';
  }

  static Future<String> getSavedSecurityAnswerForPhone(String phone) async {
    final p = cleanDigits(phone);
    if (p.length != 10) return '';
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_keySecurityAnswerPrefix$p') ?? '';
  }

  static Future<void> saveSecurityQuestionAndAnswerForPhone(
    String phone,
    String question,
    String answer,
  ) async {
    final p = cleanDigits(phone);
    if (p.length != 10) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keySecurityQuestionPrefix$p', question.trim());
    await prefs.setString('$_keySecurityAnswerPrefix$p', normalizeAnswer(answer));
  }

  static DateTime? parseExpiryDate(String? expiryDateStr) {
    if (expiryDateStr == null || expiryDateStr.length != 8) return null;
    try {
      final int day = int.parse(expiryDateStr.substring(0, 2));
      final int month = int.parse(expiryDateStr.substring(2, 4));
      final int year = int.parse(expiryDateStr.substring(4, 8));
      if (month < 1 || month > 12 || day < 1 || day > 31) return null;
      final dt = DateTime(year, month, day, 23, 59, 59);
      if (dt.day != day || dt.month != month || dt.year != year) return null;
      return dt;
    } catch (_) {
      return null;
    }
  }

  static String formatExpiryDisplay(String? expiryDateStr) {
    final dt = parseExpiryDate(expiryDateStr);
    if (dt == null) return expiryDateStr ?? 'N/A';
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    return '$d-$m-$y';
  }

  static Future<bool> hasInternetConnection() async => true;

  static Future<bool> isAdminUser() async {
    final prefs = await SharedPreferences.getInstance();
    final phone = prefs.getString(_keyUserPhone) ?? '';
    return isAdminPhone(phone) && (prefs.getBool(_keyIsAdmin) ?? false);
  }

  static Future<bool> hasEverActivated() async {
    if (kBypassActivationForDev) return true;
    if (await isAdminUser()) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyIsActivated) ?? false;
  }

  static Future<bool> isActivated() async {
    if (kBypassActivationForDev) return true;
    if (await isAdminUser()) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyIsActivated) ?? false;
  }

  static Future<bool> isAppExpired() async {
    if (kBypassActivationForDev) return false;
    if (await isAdminUser()) return false;
    final prefs = await SharedPreferences.getInstance();
    final activated = prefs.getBool(_keyIsActivated) ?? false;
    if (!activated) return true;
    final expiryStr = prefs.getString(_keyExpiryDateStr);
    final expiryDt = parseExpiryDate(expiryStr);
    if (expiryDt == null) return true;
    return DateTime.now().isAfter(expiryDt);
  }

  static Future<String> getSavedPhone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyUserPhone) ?? '';
  }

  static Future<String> getSavedExpiryDisplay() async {
    if (kBypassActivationForDev) return 'Dev Bypass (Unlimited)';
    if (await isAdminUser()) return 'Unlimited (Admin)';
    final prefs = await SharedPreferences.getInstance();
    return formatExpiryDisplay(prefs.getString(_keyExpiryDateStr));
  }

  static Future<bool> ensureCanModify(BuildContext context) async {
    if (kBypassActivationForDev) return true;
    if (await isAdminUser()) return true;
    if (!await isAppExpired()) return true;
    if (context.mounted) {
      await showRenewalRequiredDialog(context);
    }
    return false;
  }

  static Future<void> showRenewalRequiredDialog(BuildContext context) async {
    if (kBypassActivationForDev || await isAdminUser()) return;
    final expiryDisplay = await getSavedExpiryDisplay();
    if (!context.mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange),
              SizedBox(width: 8),
              Text('Renewal Required'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your offline validity ended on $expiryDisplay.\n\n'
                'Old data remains visible. Enter a new 16-digit offline key to renew.',
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.amber.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade700),
                ),
                child: const Text(
                  'To renewal contact +91 8985498085',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                    color: Colors.black87,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(dialogContext);
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ActivationScreen()),
                );
              },
              child: const Text('Renew Offline'),
            ),
          ],
        );
      },
    );
  }

  static Future<bool> activateOfflineWithKey(
    BuildContext context,
    String phone,
    String activationKey,
  ) async {
    final cleanPhone = cleanDigits(phone);
    if (cleanPhone.length != 10) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid 10-digit Mobile Number!')),
        );
      }
      return false;
    }

    final validExpiryStr = extractValidExpiryFromKey(cleanPhone, activationKey);
    if (validExpiryStr == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Invalid or expired offline key! For activation key contact +91 8985498085',
            ),
          ),
        );
      }
      return false;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserPhone, cleanPhone);
    await prefs.setString(_keyExpiryDateStr, validExpiryStr);
    await prefs.setString(_keyActivatedKey, cleanDigits(activationKey));
    await prefs.setBool(_keyIsAdmin, false);
    await prefs.setBool(_keyIsActivated, true);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Activated offline until ${formatExpiryDisplay(validExpiryStr)}!',
          ),
        ),
      );
    }
    return true;
  }

  static Future<bool> promptAdminSecretCode(BuildContext context) async {
    if (await isAdminSecretVerifiedToday()) {
      return true;
    }
    final codeCtrl = TextEditingController();
    bool unlocked = false;
    if (!context.mounted) return false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.vpn_key, color: Colors.green),
              SizedBox(width: 8),
              Text('Admin Secret Code'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Enter your Admin Secret Code (asked once per day).',
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: codeCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Secret Code',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.lock),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (codeCtrl.text.trim() == kAdminSecretCode) {
                  await markAdminSecretVerifiedToday();
                  unlocked = true;
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                } else {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Invalid Secret Code!')),
                    );
                  }
                }
              },
              child: const Text('Unlock'),
            ),
          ],
        );
      },
    );
    codeCtrl.dispose();
    return unlocked;
  }

  static Future<void> showAdminApprovalPanel(
    BuildContext context, {
    String initialPhone = '',
    bool requireSecretCode = true,
  }) async {
    if (!await isAdminUser()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Admin access only!')),
        );
      }
      return;
    }
    if (requireSecretCode) {
      final ok = await ensureAdminSecretVerifiedOncePerDay(context);
      if (!ok || !context.mounted) return;
    }

    final phoneCtrl = TextEditingController(text: initialPhone);
    final expiryCtrl = TextEditingController();
    String generatedKey = '';

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Offline Key Generator & Expiry'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      decoration: const InputDecoration(
                        labelText: 'Mobile Number (10 digits)',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: expiryCtrl,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: 'Expiry Date (DD-MM-YYYY)',
                        hintText: 'e.g., 12-12-2026',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () {
                          final p = cleanDigits(phoneCtrl.text.trim());
                          final exp = cleanDigits(expiryCtrl.text.trim());
                          final key = buildExpectedOfflineKey(p, exp);
                          if (key.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Enter 10-digit phone and DD-MM-YYYY expiry',
                                ),
                              ),
                            );
                            return;
                          }
                          setDialogState(() => generatedKey = key);
                        },
                        child: const Text('Generate 16-Digit Key'),
                      ),
                    ),
                    if (generatedKey.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SelectableText(
                        generatedKey,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: generatedKey));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Key copied!')),
                          );
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Copy Key'),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final p = cleanDigits(phoneCtrl.text.trim());
                    final exp = cleanDigits(expiryCtrl.text.trim());
                    final dt = parseExpiryDate(exp);
                    if (p.length != 10 ||
                        exp.length != 8 ||
                        dt == null ||
                        DateTime.now().isAfter(dt)) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Enter valid 10-digit mobile and future DD-MM-YYYY',
                          ),
                        ),
                      );
                      return;
                    }
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setString(_keyUserPhone, p);
                    await prefs.setString(_keyExpiryDateStr, exp);
                    await prefs.setBool(_keyIsActivated, true);
                    if (!isAdminPhone(p)) {
                      await prefs.setBool(_keyIsAdmin, false);
                    }
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Saved validity for $p till ${formatExpiryDisplay(exp)}',
                          ),
                        ),
                      );
                    }
                  },
                  child: const Text('Apply Expiry'),
                ),
              ],
            );
          },
        );
      },
    );
    phoneCtrl.dispose();
    expiryCtrl.dispose();
  }

  static Future<bool> showForgotPinDialog(
    BuildContext context, {
    String targetPhone = '',
  }) async {
    final phoneCtrl = TextEditingController(text: targetPhone);
    final answerCtrl = TextEditingController();
    final newPinCtrl = TextEditingController();
    final confirmPinCtrl = TextEditingController();
    String activeQuestion = kDefaultSecurityQuestions.first;

    final initialCleanPhone = cleanDigits(targetPhone);
    if (initialCleanPhone.length == 10) {
      final q = await getSavedSecurityQuestionForPhone(initialCleanPhone);
      if (q.isNotEmpty) activeQuestion = q;
    }

    bool resetDone = false;
    if (!context.mounted) return false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.lock_reset, color: Colors.green),
                  SizedBox(width: 8),
                  Text('Forgot 6-Digit PIN'),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      decoration: const InputDecoration(
                        labelText: 'Mobile Number (10 digits)',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                      onChanged: (val) async {
                        final p = cleanDigits(val);
                        if (p.length == 10) {
                          final q = await getSavedSecurityQuestionForPhone(p);
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              activeQuestion = q.isNotEmpty
                                  ? q
                                  : kDefaultSecurityQuestions.first;
                            });
                          }
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      activeQuestion,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: answerCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Your Security Answer',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: newPinCtrl,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        labelText: 'New 6-Digit PIN',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmPinCtrl,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        labelText: 'Confirm 6-Digit PIN',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final p = cleanDigits(phoneCtrl.text.trim());
                    final givenAnswer = normalizeAnswer(answerCtrl.text);
                    final newPin = cleanDigits(newPinCtrl.text.trim());
                    final confirmPin = cleanDigits(confirmPinCtrl.text.trim());
                    if (p.length != 10) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Enter valid 10-digit mobile number!'),
                        ),
                      );
                      return;
                    }
                    final existingPin = await getSavedSecurityPinForPhone(p);
                    if (existingPin.length != 6) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('No PIN setup found for this number!'),
                        ),
                      );
                      return;
                    }
                    final savedAnswer = await getSavedSecurityAnswerForPhone(p);
                    if (savedAnswer.isNotEmpty && givenAnswer != savedAnswer) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Security answer is incorrect!'),
                        ),
                      );
                      return;
                    }
                    if (newPin.length != 6 || newPin != confirmPin) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Enter matching 6-digit PINs!'),
                        ),
                      );
                      return;
                    }
                    if (savedAnswer.isEmpty && givenAnswer.isNotEmpty) {
                      await saveSecurityQuestionAndAnswerForPhone(
                        p,
                        activeQuestion,
                        givenAnswer,
                      );
                    }
                    await saveSecurityPinForPhone(p, newPin);
                    resetDone = true;
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('6-Digit PIN reset successfully!'),
                        ),
                      );
                    }
                  },
                  child: const Text('Reset PIN'),
                ),
              ],
            );
          },
        );
      },
    );
    phoneCtrl.dispose();
    answerCtrl.dispose();
    newPinCtrl.dispose();
    confirmPinCtrl.dispose();
    return resetDone;
  }
}

class SecurityLoginScreen extends StatefulWidget {
  final VoidCallback? onLoginSuccess;
  const SecurityLoginScreen({
    super.key,
    this.onLoginSuccess,
  });

  @override
  State<SecurityLoginScreen> createState() => _SecurityLoginScreenState();
}

class _SecurityLoginScreenState extends State<SecurityLoginScreen> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _pinCtrl = TextEditingController();
  final TextEditingController _confirmPinCtrl = TextEditingController();
  final TextEditingController _answerCtrl = TextEditingController();
  String _selectedQuestion = kDefaultSecurityQuestions.first;
  String _savedPinForCurrentPhone = '';
  bool _loading = true;
  bool _obscurePin = true;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _loadInitialState();
  }

  Future<void> _loadInitialState() async {
    final phone = await ActivationHelper.getSavedPhone();
    String pin = '';
    String question = '';
    if (phone.length == 10) {
      pin = await ActivationHelper.getSavedSecurityPinForPhone(phone);
      question =
          await ActivationHelper.getSavedSecurityQuestionForPhone(phone);
    }
    if (!mounted) return;
    setState(() {
      if (phone.isNotEmpty) _phoneCtrl.text = phone;
      _savedPinForCurrentPhone = pin;
      if (question.isNotEmpty && kDefaultSecurityQuestions.contains(question)) {
        _selectedQuestion = question;
      }
      _loading = false;
    });
  }

  Future<void> _onPhoneChanged(String value) async {
    final p = ActivationHelper.cleanDigits(value);
    if (p.length == 10) {
      final pin = await ActivationHelper.getSavedSecurityPinForPhone(p);
      final q = await ActivationHelper.getSavedSecurityQuestionForPhone(p);
      if (!mounted) return;
      setState(() {
        _savedPinForCurrentPhone = pin;
        if (q.isNotEmpty && kDefaultSecurityQuestions.contains(q)) {
          _selectedQuestion = q;
        }
        _errorText = null;
      });
    } else if (_savedPinForCurrentPhone.isNotEmpty) {
      setState(() {
        _savedPinForCurrentPhone = '';
        _errorText = null;
      });
    }
  }

  bool get _isFirstTimeSetupForPhone {
    final p = ActivationHelper.cleanDigits(_phoneCtrl.text);
    return p.length == 10 && _savedPinForCurrentPhone.length != 6;
  }

  Future<void> _goAfterLogin(String enteredPhone,
      {bool adminVerified = false}) async {
    if (widget.onLoginSuccess != null) {
      widget.onLoginSuccess!();
      return;
    }
    if (!mounted) return;

    if (ActivationHelper.isAdminPhone(enteredPhone) && adminVerified) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainDashboardScreen()),
        (route) => false,
      );
      return;
    }

    final activated = await ActivationHelper.isActivated();
    final expired = await ActivationHelper.isAppExpired();
    if (!mounted) return;

    if (activated && !expired) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const MainDashboardScreen()),
        (route) => false,
      );
    } else {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const ActivationScreen()),
        (route) => false,
      );
    }
  }

  Future<void> _handleSubmit() async {
    setState(() => _errorText = null);
    final phone = ActivationHelper.cleanDigits(_phoneCtrl.text);
    final pin = ActivationHelper.cleanDigits(_pinCtrl.text);

    if (phone.length != 10) {
      setState(() => _errorText = 'Enter a valid 10-digit mobile number.');
      return;
    }
    if (pin.length != 6) {
      setState(() => _errorText = 'Enter a valid 6-digit numeric PIN.');
      return;
    }

    final existingPin =
        await ActivationHelper.getSavedSecurityPinForPhone(phone);

    if (existingPin.length != 6) {
      final confirmPin = ActivationHelper.cleanDigits(_confirmPinCtrl.text);
      final answer = _answerCtrl.text.trim();
      if (pin != confirmPin) {
        setState(() => _errorText = 'PIN and Confirm PIN do not match.');
        return;
      }
      if (answer.isEmpty) {
        setState(() => _errorText = 'Please answer the security question.');
        return;
      }
      await ActivationHelper.saveUserPhone(phone);
      await ActivationHelper.saveSecurityPinForPhone(phone, pin);
      await ActivationHelper.saveSecurityQuestionAndAnswerForPhone(
        phone,
        _selectedQuestion,
        answer,
      );
      if (!mounted) return;
      setState(() => _savedPinForCurrentPhone = pin);
    } else {
      if (pin != existingPin) {
        if (!ActivationHelper.isAdminPhone(phone)) {
          await ActivationHelper.clearAdminFlagForPhone(phone);
        }
        setState(() => _errorText = 'Incorrect 6-digit PIN for this number.');
        return;
      }
      await ActivationHelper.saveUserPhone(phone);
    }

    if (ActivationHelper.isAdminPhone(phone)) {
      final secretOk =
          await ActivationHelper.ensureAdminSecretVerifiedOncePerDay(context);
      if (!mounted) return;
      if (!secretOk) {
        setState(
          () => _errorText = 'Admin Secret Code required to login as Admin.',
        );
        return;
      }
      await ActivationHelper.activateAdminLocally(phone);
      await _goAfterLogin(phone, adminVerified: true);
      return;
    }

    await ActivationHelper.clearAdminFlagForPhone(phone);
    await _goAfterLogin(phone, adminVerified: false);
  }

  Future<void> _handleForgotPin() async {
    final reset = await ActivationHelper.showForgotPinDialog(
      context,
      targetPhone: ActivationHelper.cleanDigits(_phoneCtrl.text),
    );
    if (reset && mounted) {
      final p = ActivationHelper.cleanDigits(_phoneCtrl.text);
      final updatedPin = p.length == 10
          ? await ActivationHelper.getSavedSecurityPinForPhone(p)
          : '';
      setState(() {
        _savedPinForCurrentPhone = updatedPin;
        _pinCtrl.clear();
        _confirmPinCtrl.clear();
        _errorText = null;
      });
    }
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    _confirmPinCtrl.dispose();
    _answerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final isSetup = _isFirstTimeSetupForPhone;
    return Scaffold(
      appBar: AppBar(
        title: Text(isSetup ? 'Setup Security PIN' : 'Login'),
        backgroundColor: Colors.green.shade700,
        foregroundColor: Colors.white,
        centerTitle: true,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Card(
            elevation: 4,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: Colors.green.withOpacity(0.15),
                    child: Icon(
                      Icons.verified_user,
                      size: 30,
                      color: Colors.green.shade700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isSetup
                        ? 'Create 6-Digit PIN & Security Question'
                        : 'Enter Your 6-Digit PIN',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    onChanged: _onPhoneChanged,
                    decoration: const InputDecoration(
                      labelText: 'Mobile Number (10 digits)',
                      border: OutlineInputBorder(),
                      counterText: '',
                      prefixIcon: Icon(Icons.phone),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pinCtrl,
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
                      border: const OutlineInputBorder(),
                      counterText: '',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePin ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () =>
                            setState(() => _obscurePin = !_obscurePin),
                      ),
                    ),
                  ),
                  if (isSetup) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _confirmPinCtrl,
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
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      value: _selectedQuestion,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Security Question',
                        border: OutlineInputBorder(),
                      ),
                      items: kDefaultSecurityQuestions
                          .map(
                            (q) => DropdownMenuItem<String>(
                              value: q,
                              child: Text(q, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedQuestion = val);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _answerCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Your Security Answer',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  if (_errorText != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorText!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.red,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _handleSubmit,
                      child: Text(
                        isSetup ? 'Save & Continue' : 'Login',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  if (!isSetup) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _handleForgotPin,
                      child: const Text('Forgot PIN?'),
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

class ActivationScreen extends StatefulWidget {
  const ActivationScreen({super.key});

  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends State<ActivationScreen> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _keyCtrl = TextEditingController();
  bool _activating = false;
  String _statusText =
      'Enter your 10-digit mobile number and 16-digit offline activation key.';

  @override
  void initState() {
    super.initState();
    _loadSavedPhone();
  }

  Future<void> _loadSavedPhone() async {
    final savedPhone = await ActivationHelper.getSavedPhone();
    if (!mounted) return;
    if (savedPhone.isNotEmpty) {
      _phoneCtrl.text = savedPhone;
    }
  }

  void _openDashboard() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainDashboardScreen()),
      (route) => false,
    );
  }

  Future<void> _activateOffline() async {
    setState(() => _activating = true);
    final ok = await ActivationHelper.activateOfflineWithKey(
      context,
      _phoneCtrl.text,
      _keyCtrl.text,
    );
    if (!mounted) return;
    setState(() => _activating = false);
    if (ok) {
      _openDashboard();
    } else {
      setState(() {
        _statusText =
            'Invalid key or expired date. For activation key contact +91 8985498085';
      });
    }
  }

  Future<void> _openAdminPanel() async {
    final phone = ActivationHelper.cleanDigits(_phoneCtrl.text);
    await ActivationHelper.showAdminApprovalPanel(
      context,
      initialPhone: phone,
      requireSecretCode: true,
    );
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Offline Activation'),
        backgroundColor: Colors.green.shade700,
        foregroundColor: Colors.white,
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Key Generator & Expiry',
            icon: const Icon(Icons.admin_panel_settings),
            onPressed: _openAdminPanel,
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Card(
            elevation: 4,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: Colors.green.withOpacity(0.15),
                    child: Icon(
                      Icons.vpn_key,
                      size: 30,
                      color: Colors.green.shade700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Offline Key Activation',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Offline validation using mobile digits and expiry date.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: Colors.black54),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    decoration: const InputDecoration(
                      labelText: 'Mobile Number (10 digits)',
                      border: OutlineInputBorder(),
                      counterText: '',
                      prefixIcon: Icon(Icons.phone_android),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _keyCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 16,
                    decoration: const InputDecoration(
                      labelText: '16-Digit Activation Key',
                      hintText: 'e.g., 9152910288204826',
                      border: OutlineInputBorder(),
                      counterText: '',
                      prefixIcon: Icon(Icons.key),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.green.shade200),
                    ),
                    child: const Text(
                      'For activation key contact +91 8985498085',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: _activating ? null : _activateOffline,
                      icon: _activating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.lock_open),
                      label: const Text(
                        'Activate Offline',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Text(
                      _statusText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}