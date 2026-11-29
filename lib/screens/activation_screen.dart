import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../main.dart';

/// Set to true while testing/developing on laptop to bypass activation & expiry checks.
/// Set back to false before building release APKs for users.
const bool kBypassActivationForDev = true;

/// Replace '9999999999' with YOUR actual 10-digit Admin mobile number.
const String kAdminMobileNumber = '9999999999';

/// Replace with a private secret code only YOU know to unlock Admin access & Admin Panel.
const String kAdminSecretCode = 'CHANGE_THIS_SECRET_CODE';

/// Key-Value sync base URL (requires Internet while requesting, approving, or syncing activation).
const String kActivationSyncBaseUrl = 'https://keyvalue.immanuel.co/api/KeyVal';
const String _kStorePrefix = 'abhi_act_v2_';
const String _kPendingIndexKey = '${_kStorePrefix}pending_users';

const List<String> kDefaultSecurityQuestions = [
  'What is your favorite childhood nickname?',
  'What is your native village / town name?',
  'What is your first school name?',
  'What is your favorite food item?',
];

class _SimpleWebSafeHttp {
  static Future<String?> getRaw(String url) async {
    try {
      final uri = Uri.parse(url);
      final bundle = NetworkAssetBundle(uri);
      final byteData = await bundle.load('');
      return utf8.decode(byteData.buffer.asUint8List());
    } catch (_) {
      return null;
    }
  }

  static Future<bool> postRaw(String url) async {
    try {
      final uri = Uri.parse(url);
      final bundle = NetworkAssetBundle(uri);
      await bundle.load('');
      return true;
    } catch (_) {
      return false;
    }
  }
}

class ActivationHelper {
  static const String _keyIsActivated = 'is_activated';
  static const String _keyIsAdmin = 'is_admin_user';
  static const String _keyUserPhone = 'user_phone';
  static const String _keyExpiryDateStr = 'app_expiry_date'; // DDMMYYYY
  static const String _keySecurityPin = 'security_login_pin_6';
  static const String _keySecurityQuestion = 'security_question_text';
  static const String _keySecurityAnswer = 'security_answer_normalized';

  static String cleanDigits(String value) => value.replaceAll(RegExp(r'[^0-9]'), '');

  static String normalizeAnswer(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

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

  static Future<String> getSavedSecurityPin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keySecurityPin) ?? '';
  }

  static Future<void> saveSecurityPin(String pin) async {
    final cleanPin = cleanDigits(pin);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySecurityPin, cleanPin);
  }

  static Future<String> getSavedSecurityQuestion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keySecurityQuestion) ?? '';
  }

  static Future<String> getSavedSecurityAnswer() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keySecurityAnswer) ?? '';
  }

  static Future<void> saveSecurityQuestionAndAnswer(String question, String answer) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySecurityQuestion, question.trim());
    await prefs.setString(_keySecurityAnswer, normalizeAnswer(answer));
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

  static Future<bool> hasInternetConnection() async {
    final res = await _SimpleWebSafeHttp.getRaw(
      '$kActivationSyncBaseUrl/getVal/${_kStorePrefix}ping',
    );
    return res != null;
  }

  static Future<bool> isAdminUser() async {
    final prefs = await SharedPreferences.getInstance();
    final phone = prefs.getString(_keyUserPhone) ?? '';
    if (isAdminPhone(phone)) return true;
    return (prefs.getBool(_keyIsAdmin) ?? false) && cleanDigits(kAdminMobileNumber).length == 10;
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
    final expired = await isAppExpired();
    if (!expired) return true;
    if (context.mounted) {
      await showRenewalRequiredDialog(context);
    }
    return false;
  }

  static Future<void> showRenewalRequiredDialog(BuildContext context) async {
    if (kBypassActivationForDev || await isAdminUser()) return;
    final phone = await getSavedPhone();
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
          content: Text(
            'Your subscription expired on $expiryDisplay.\n\n'
            'You can still view old entries, but new entries are locked.\n'
            'Turn ON internet and click OK to send renewal request to Admin.',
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
                Navigator.pop(dialogContext);
                if (phone.isNotEmpty) {
                  await submitOnlineRequest(context, phone, isRenewal: true);
                }
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  static Future<bool> _writeRemoteValue(String key, String value) async {
    final encoded = Uri.encodeComponent(value);
    return _SimpleWebSafeHttp.postRaw(
      '$kActivationSyncBaseUrl/updateVal/$key/$encoded',
    );
  }

  static Future<String?> _readRemoteValue(String key) async {
    final raw = await _SimpleWebSafeHttp.getRaw('$kActivationSyncBaseUrl/getVal/$key');
    if (raw == null) return null;
    final body = raw.trim();
    if (body.isEmpty || body == 'null' || body == 'Key not found') return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is String) return decoded;
    } catch (_) {}
    return body;
  }

  static Future<void> _addPhoneToPendingList(String phone) async {
    final existingRaw = await _readRemoteValue(_kPendingIndexKey);
    List<String> phones = [];
    if (existingRaw != null && existingRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(existingRaw);
        if (decoded is List) {
          phones = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }
    if (!phones.contains(phone)) {
      phones.add(phone);
      await _writeRemoteValue(_kPendingIndexKey, jsonEncode(phones));
    }
  }

  static Future<void> _removePhoneFromPendingList(String phone) async {
    final existingRaw = await _readRemoteValue(_kPendingIndexKey);
    if (existingRaw == null || existingRaw.isEmpty) return;
    try {
      final decoded = jsonDecode(existingRaw);
      if (decoded is List) {
        final updated = decoded.map((e) => e.toString()).where((p) => p != phone).toList();
        await _writeRemoteValue(_kPendingIndexKey, jsonEncode(updated));
      }
    } catch (_) {}
  }

  static Future<List<String>> fetchPendingMobileNumbers() async {
    final raw = await _readRemoteValue(_kPendingIndexKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).where((p) => p.length == 10).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<bool> submitOnlineRequest(
    BuildContext context,
    String phone, {
    bool isRenewal = false,
  }) async {
    final cleanPhone = cleanDigits(phone);
    if (cleanPhone.length != 10) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid 10-digit Mobile Number!')),
        );
      }
      return false;
    }

    if (!await hasInternetConnection()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Internet is OFF! Turn ON net to send activation request.'),
          ),
        );
      }
      return false;
    }

    final record = jsonEncode({
      'phone': cleanPhone,
      'status': 'PENDING',
      'type': isRenewal ? 'RENEWAL' : 'NEW',
      'expiry': '',
      'updatedAt': DateTime.now().toIso8601String(),
    });

    final ok = await _writeRemoteValue('${_kStorePrefix}user_$cleanPhone', record);
    if (!ok) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to reach server. Check Internet connection!')),
        );
      }
      return false;
    }

    await _addPhoneToPendingList(cleanPhone);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserPhone, cleanPhone);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Request sent to Admin! Once Admin sets Expiry & OK, app activates.'),
        ),
      );
    }
    return true;
  }

  static Future<bool> syncAndVerifyOnlineActivation(
    BuildContext context,
    String phone, {
    bool showMessages = true,
  }) async {
    final cleanPhone = cleanDigits(phone);
    if (cleanPhone.length != 10) {
      if (showMessages && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid 10-digit Mobile Number!')),
        );
      }
      return false;
    }

    if (!await hasInternetConnection()) {
      if (showMessages && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Turn ON Internet to check activation status with Admin!'),
          ),
        );
      }
      return false;
    }

    final raw = await _readRemoteValue('${_kStorePrefix}user_$cleanPhone');
    if (raw == null || raw.isEmpty) {
      if (showMessages && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No approval yet. Submit request first.')),
        );
      }
      return false;
    }

    try {
      final Map<String, dynamic> data = jsonDecode(raw);
      final String status = (data['status'] ?? '').toString().toUpperCase();
      final String expiryStr = cleanDigits((data['expiry'] ?? '').toString());

      if (status != 'APPROVED' || expiryStr.length != 8) {
        if (showMessages && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Waiting for Admin approval & Expiry Date...')),
          );
        }
        return false;
      }

      final expiryDt = parseExpiryDate(expiryStr);
      if (expiryDt == null || DateTime.now().isAfter(expiryDt)) {
        if (showMessages && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Expiry date (${formatExpiryDisplay(expiryStr)}) has passed.'),
            ),
          );
        }
        return false;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyUserPhone, cleanPhone);
      await prefs.setString(_keyExpiryDateStr, expiryStr);
      await prefs.setBool(_keyIsAdmin, false);
      await prefs.setBool(_keyIsActivated, true);

      if (showMessages && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Activated online! Valid until ${formatExpiryDisplay(expiryStr)}.',
            ),
          ),
        );
      }
      return true;
    } catch (_) {
      if (showMessages && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not parse server status.')),
        );
      }
      return false;
    }
  }

  static Future<bool> promptAdminSecretCode(BuildContext context) async {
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
                'Enter your Admin Secret Code to continue.',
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
              onPressed: () {
                if (codeCtrl.text.trim() == kAdminSecretCode) {
                  unlocked = true;
                  Navigator.pop(dialogContext);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Invalid Secret Code!')),
                  );
                }
              },
              child: const Text('Unlock'),
            ),
          ],
        );
      },
    );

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
      final ok = await promptAdminSecretCode(context);
      if (!ok || !context.mounted) return;
    }

    final phoneCtrl = TextEditingController(text: initialPhone);
    final expiryCtrl = TextEditingController();
    List<String> pendingPhones = [];
    bool loadingPending = true;
    bool saving = false;

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            if (loadingPending) {
              loadingPending = false;
              fetchPendingMobileNumbers().then((list) {
                if (dialogContext.mounted) {
                  setDialogState(() {
                    pendingPhones = list;
                    if (phoneCtrl.text.trim().isEmpty && list.isNotEmpty) {
                      phoneCtrl.text = list.first;
                    }
                  });
                }
              });
            }

            return AlertDialog(
              title: const Text('Admin: Approve & Set Expiry'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (pendingPhones.isNotEmpty) ...[
                      const Text(
                        'Pending Mobile Requests:',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: pendingPhones.map((p) {
                          final selected = cleanDigits(phoneCtrl.text) == p;
                          return ChoiceChip(
                            label: Text(p),
                            selected: selected,
                            onSelected: (_) {
                              setDialogState(() {
                                phoneCtrl.text = p;
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      decoration: const InputDecoration(
                        labelText: 'User Mobile Number (10 digits)',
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
                        hintText: 'e.g., 31-12-2026',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: saving
                      ? null
                      : () async {
                          final p = cleanDigits(phoneCtrl.text.trim());
                          final exp = cleanDigits(expiryCtrl.text.trim());

                          if (p.length != 10) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Enter valid 10-digit mobile number')),
                            );
                            return;
                          }
                          final dt = parseExpiryDate(exp);
                          if (exp.length != 8 || dt == null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Enter valid Expiry Date (DD-MM-YYYY)')),
                            );
                            return;
                          }
                          if (DateTime.now().isAfter(dt)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Expiry date must be in the future')),
                            );
                            return;
                          }

                          if (!await hasInternetConnection()) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Turn ON Internet to approve user activation!'),
                                ),
                              );
                            }
                            return;
                          }

                          setDialogState(() => saving = true);
                          final payload = jsonEncode({
                            'phone': p,
                            'status': 'APPROVED',
                            'expiry': exp,
                            'approvedAt': DateTime.now().toIso8601String(),
                          });

                          final ok = await _writeRemoteValue('${_kStorePrefix}user_$p', payload);
                          if (!ok) {
                            setDialogState(() => saving = false);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Approval failed. Check Internet!')),
                              );
                            }
                            return;
                          }

                          await _removePhoneFromPendingList(p);

                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Approved $p till ${formatExpiryDisplay(exp)}!',
                                ),
                              ),
                            );
                          }
                        },
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('OK'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  static Future<bool> showForgotPinDialog(
    BuildContext context, {
    String registeredPhone = '',
  }) async {
    final phoneCtrl = TextEditingController(text: registeredPhone);
    final savedQuestion = await getSavedSecurityQuestion();
    final savedAnswer = await getSavedSecurityAnswer();
    final answerCtrl = TextEditingController();
    final newPinCtrl = TextEditingController();
    final confirmPinCtrl = TextEditingController();

    final String activeQuestion =
        savedQuestion.isNotEmpty ? savedQuestion : kDefaultSecurityQuestions.first;
    bool resetDone = false;

    if (!context.mounted) return false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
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
                const Text(
                  'Verify your registered mobile number and security question answer to reset PIN.',
                  style: TextStyle(fontSize: 13, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  decoration: const InputDecoration(
                    labelText: 'Registered Mobile Number',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Security Question:',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: Text(
                    activeQuestion,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(height: 10),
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
                    const SnackBar(content: Text('Enter valid 10-digit mobile number!')),
                  );
                  return;
                }
                if (registeredPhone.isNotEmpty && p != cleanDigits(registeredPhone)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Mobile number does not match registered number!')),
                  );
                  return;
                }
                if (givenAnswer.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Enter your security question answer!')),
                  );
                  return;
                }
                if (savedAnswer.isNotEmpty && givenAnswer != savedAnswer) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Security answer is incorrect!')),
                  );
                  return;
                }
                if (newPin.length != 6) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('New PIN must be exactly 6 digits!')),
                  );
                  return;
                }
                if (newPin != confirmPin) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('New PIN and Confirm PIN do not match!')),
                  );
                  return;
                }

                if (savedAnswer.isEmpty) {
                  await saveSecurityQuestionAndAnswer(activeQuestion, givenAnswer);
                }
                await saveSecurityPin(newPin);
                resetDone = true;
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('6-Digit PIN reset successfully! Login now.')),
                  );
                }
              },
              child: const Text('Reset PIN'),
            ),
          ],
        );
      },
    );

    return resetDone;
  }
}

/// Security Login Screen shown after activation so the app never auto-opens without login.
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
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController pinController = TextEditingController();
  final TextEditingController answerController = TextEditingController();

  String _selectedQuestion = kDefaultSecurityQuestions.first;
  String _expectedPhone = '';
  String _savedPin = '';
  String _savedAnswer = '';
  bool _loading = true;
  bool _settingNewPin = false;

  @override
  void initState() {
    super.initState();
    _loadSecurityInfo();
  }

  @override
  void dispose() {
    phoneController.dispose();
    pinController.dispose();
    answerController.dispose();
    super.dispose();
  }

  Future<void> _loadSecurityInfo() async {
    final phone = await ActivationHelper.getSavedPhone();
    final pin = await ActivationHelper.getSavedSecurityPin();
    final question = await ActivationHelper.getSavedSecurityQuestion();
    final answer = await ActivationHelper.getSavedSecurityAnswer();

    if (!mounted) return;
    setState(() {
      _expectedPhone = phone;
      _savedPin = pin;
      _savedAnswer = answer;
      if (question.isNotEmpty) {
        _selectedQuestion = question;
      }
      // Keep phoneController empty so no default phone number appears on login.
      _settingNewPin = pin.length != 6 || answer.isEmpty;
      _loading = false;
    });
  }

  Future<void> _onForgotPinPressed() async {
    final currentPhone = ActivationHelper.cleanDigits(phoneController.text.trim());
    final targetPhone = _expectedPhone.isNotEmpty ? _expectedPhone : currentPhone;
    final resetOk = await ActivationHelper.showForgotPinDialog(
      context,
      registeredPhone: targetPhone,
    );
    if (resetOk && mounted) {
      pinController.clear();
      answerController.clear();
      await _loadSecurityInfo();
    }
  }

  Future<void> _onLoginPressed() async {
    final enteredPhone = ActivationHelper.cleanDigits(phoneController.text.trim());
    final enteredPin = ActivationHelper.cleanDigits(pinController.text.trim());

    if (enteredPhone.length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter valid 10-digit Mobile Number!')),
      );
      return;
    }

    if (_expectedPhone.isNotEmpty && enteredPhone != _expectedPhone) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mobile number does not match activated account!')),
      );
      return;
    }

    if (enteredPin.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Security PIN must be exactly 6 digits!')),
      );
      return;
    }

    if (_settingNewPin) {
      final ans = ActivationHelper.normalizeAnswer(answerController.text);
      if (ans.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a Security Question answer for PIN recovery!')),
        );
        return;
      }
      await ActivationHelper.saveSecurityQuestionAndAnswer(_selectedQuestion, ans);
      await ActivationHelper.saveSecurityPin(enteredPin);
    } else {
      if (_savedAnswer.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Security question not set. Use Forgot PIN to configure.')),
        );
        return;
      }
      if (enteredPin != _savedPin) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid 6-Digit PIN! Use Forgot PIN if forgotten.')),
        );
        return;
      }
    }

    if (!mounted) return;
    if (widget.onLoginSuccess != null) {
      widget.onLoginSuccess!();
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => MainDashboardScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Security Login'),
        backgroundColor: Colors.green.shade700,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              children: [
                Icon(Icons.verified_user, size: 74, color: Colors.green.shade700),
                const SizedBox(height: 14),
                Text(
                  _settingNewPin ? 'Set 6-Digit PIN & Security Q' : 'Secure 6-Digit PIN Login',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _settingNewPin
                      ? 'Create a 6-digit PIN and a Security Question answer for password reset.'
                      : 'App does not open automatically. Enter your Mobile Number and 6-digit PIN.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13.5, color: Colors.black54),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  decoration: const InputDecoration(
                    labelText: 'Registered Mobile Number',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.phone),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: pinController,
                  keyboardType: TextInputType.number,
                  obscureText: true,
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: _settingNewPin ? 'Create 6-Digit PIN' : 'Enter 6-Digit PIN',
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock),
                    counterText: '',
                  ),
                ),
                if (_settingNewPin) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: kDefaultSecurityQuestions.contains(_selectedQuestion)
                        ? _selectedQuestion
                        : kDefaultSecurityQuestions.first,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Select Security Question',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.help_outline),
                    ),
                    items: kDefaultSecurityQuestions
                        .map((q) => DropdownMenuItem(value: q, child: Text(q)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedQuestion = val);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: answerController,
                    decoration: const InputDecoration(
                      labelText: 'Security Question Answer',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.key),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                if (!_settingNewPin)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _onForgotPinPressed,
                      child: const Text('Forgot PIN?'),
                    ),
                  ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.login),
                  label: Text(
                    _settingNewPin ? 'Save PIN, Question & Login' : 'Login to App',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  onPressed: _onLoginPressed,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// User enters ONLY 10-digit mobile number; Admin sets Expiry Date online & clicks OK.
class ActivationScreen extends StatefulWidget {
  final bool isRenewalMode;
  final VoidCallback? onActivatedSuccess;

  const ActivationScreen({
    super.key,
    this.isRenewalMode = false,
    this.onActivatedSuccess,
  });

  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends State<ActivationScreen> {
  final TextEditingController phoneController = TextEditingController();
  bool _busy = false;
  bool _isExpired = false;
  String _statusBanner = '';

  @override
  void initState() {
    super.initState();
    _initScreen();
  }

  @override
  void dispose() {
    phoneController.dispose();
    super.dispose();
  }

  Future<void> _openAfterActivation() async {
    if (!mounted) return;
    if (widget.onActivatedSuccess != null) {
      widget.onActivatedSuccess!();
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const SecurityLoginScreen()),
    );
  }

  Future<void> _initScreen() async {
    final prefs = await SharedPreferences.getInstance();
    final savedPhone = prefs.getString(ActivationHelper._keyUserPhone) ?? '';
    final savedExpiry = prefs.getString(ActivationHelper._keyExpiryDateStr);
    final expired = await ActivationHelper.isAppExpired();

    if (!mounted) return;
    setState(() {
      if (savedPhone.isNotEmpty) {
        phoneController.text = savedPhone;
      }
      _isExpired = expired;
      if (savedExpiry != null && savedExpiry.length == 8) {
        final formatted = ActivationHelper.formatExpiryDisplay(savedExpiry);
        _statusBanner = expired
            ? 'Expired on: $formatted (View old data allowed; new entries need renewal)'
            : 'Active until: $formatted';
      }
    });

    if (!kBypassActivationForDev &&
        savedPhone.isNotEmpty &&
        await ActivationHelper.hasInternetConnection()) {
      final activated = await ActivationHelper.syncAndVerifyOnlineActivation(
        context,
        savedPhone,
        showMessages: false,
      );
      if (activated && mounted) {
        await _openAfterActivation();
      }
    }
  }

  Future<void> _onSubmitMobile() async {
    final cleanPhone = ActivationHelper.cleanDigits(phoneController.text.trim());
    if (cleanPhone.length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid 10-digit Mobile Number!')),
      );
      return;
    }

    if (ActivationHelper.isAdminPhone(cleanPhone)) {
      final codeOk = await ActivationHelper.promptAdminSecretCode(context);
      if (!codeOk || !mounted) return;
      await ActivationHelper.activateAdminLocally(cleanPhone);
      await _openAfterActivation();
      return;
    }

    setState(() => _busy = true);
    final sent = await ActivationHelper.submitOnlineRequest(
      context,
      cleanPhone,
      isRenewal: widget.isRenewalMode,
    );
    if (!mounted) return;
    setState(() => _busy = false);

    if (sent) {
      final alreadyApproved = await ActivationHelper.syncAndVerifyOnlineActivation(
        context,
        cleanPhone,
        showMessages: false,
      );
      if (alreadyApproved && mounted) {
        await _openAfterActivation();
      }
    }
  }

  Future<void> _onCheckActivationNow() async {
    final cleanPhone = ActivationHelper.cleanDigits(phoneController.text.trim());
    if (ActivationHelper.isAdminPhone(cleanPhone)) {
      final codeOk = await ActivationHelper.promptAdminSecretCode(context);
      if (!codeOk || !mounted) return;
      await ActivationHelper.activateAdminLocally(cleanPhone);
      await _openAfterActivation();
      return;
    }

    setState(() => _busy = true);
    final ok = await ActivationHelper.syncAndVerifyOnlineActivation(
      context,
      cleanPhone,
      showMessages: true,
    );
    if (!mounted) return;
    setState(() => _busy = false);

    if (ok) {
      await _openAfterActivation();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isRenewalMode ? 'Subscription Renewal' : 'App Activation'),
        backgroundColor: Colors.green.shade700,
        foregroundColor: Colors.white,
        actions: [
          if (_isExpired)
            TextButton(
              onPressed: _openAfterActivation,
              child: const Text(
                'Old Data',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              children: [
                Icon(
                  _isExpired ? Icons.lock_clock : Icons.phonelink_lock,
                  size: 76,
                  color: _isExpired ? Colors.orange.shade700 : Colors.green.shade700,
                ),
                const SizedBox(height: 16),
                Text(
                  _isExpired ? 'Renewal Required' : 'Mobile Activation',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: _isExpired ? Colors.orange.shade800 : Colors.green.shade800,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Keep Internet ON while submitting & activating.\n'
                  'Enter only your Mobile Number — Admin sets the Expiry Date online and clicks OK.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: Colors.black54),
                ),
                if (_statusBanner.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _isExpired ? Colors.orange.shade50 : Colors.green.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _isExpired ? Colors.orange.shade300 : Colors.green.shade300,
                      ),
                    ),
                    child: Text(
                      _statusBanner,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _isExpired ? Colors.orange.shade900 : Colors.green.shade900,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  decoration: const InputDecoration(
                    labelText: 'Mobile Number (10 digits)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.phone),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.send),
                  label: const Text(
                    'Submit Request (Net ON)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  onPressed: _busy ? null : _onSubmitMobile,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                    side: BorderSide(color: Colors.green.shade700),
                  ),
                  icon: Icon(Icons.sync, color: Colors.green.shade700),
                  label: Text(
                    'Check Activation Status',
                    style: TextStyle(color: Colors.green.shade800, fontWeight: FontWeight.bold),
                  ),
                  onPressed: _busy ? null : _onCheckActivationNow,
                ),
                if (_isExpired) ...[
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: _openAfterActivation,
                    child: const Text('View Old Entries (Read-Only)'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}