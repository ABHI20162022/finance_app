import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart';

/// Set to true while testing/developing on laptop to bypass activation & expiry checks.
/// Set back to false before building release APKs for users.
const bool kBypassActivationForDev = false;

/// Admin mobile number.
const String kAdminMobileNumber = '8985498085';

/// Private secret code to unlock Admin access & Admin Panel.
const String kAdminSecretCode = 'KOTI_1986=@';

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

class _SimpleHttp {
  static Future<String?> getRaw(String url) async {
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 10);
      final request = await client.getUrl(Uri.parse(url));
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      return await response.transform(utf8.decoder).join();
    } catch (_) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  static Future<bool> postRaw(String url) async {
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 10);
      final request = await client.postUrl(Uri.parse(url));
      request.contentLength = 0;
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      await response.drain<void>();
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client?.close(force: true);
    }
  }
}

class ActivationHelper {
  static const String _keyIsActivated = 'is_activated';
  static const String _keyIsAdmin = 'is_admin_user';
  static const String _keyUserPhone = 'user_phone';
  static const String _keyExpiryDateStr = 'app_expiry_date'; // DDMMYYYY
  static const String _keySecurityPinPrefix = 'security_login_pin_6_';
  static const String _keySecurityQuestionPrefix = 'security_question_text_';
  static const String _keySecurityAnswerPrefix = 'security_answer_normalized_';
  static const String _keyAdminSecretVerifiedDate =
      'admin_secret_verified_date'; // YYYY-MM-DD

  static String cleanDigits(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  static String normalizeAnswer(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String _todayDateKey() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static Future<bool> isAdminSecretVerifiedToday() async {
    final prefs = await SharedPreferences.getInstance();
    final savedDate = prefs.getString(_keyAdminSecretVerifiedDate) ?? '';
    return savedDate == _todayDateKey();
  }

  static Future<void> markAdminSecretVerifiedToday() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAdminSecretVerifiedDate, _todayDateKey());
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
      String phone, String question, String answer) async {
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

  static Future<bool> hasInternetConnection() async {
    final googleRes = await _SimpleHttp.getRaw('https://www.google.com');
    if (googleRes != null) return true;

    final apiRes = await _SimpleHttp.getRaw(
      '$kActivationSyncBaseUrl/getVal/${_kStorePrefix}ping',
    );
    if (apiRes != null) return true;

    final hosts = [
      'keyvalue.immanuel.co',
      'dns.google',
      'one.one.one.one',
    ];
    for (final host in hosts) {
      try {
        final lookup = await InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 6));
        if (lookup.isNotEmpty && lookup.first.rawAddress.isNotEmpty) {
          return true;
        }
      } catch (_) {}
    }

    return false;
  }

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
            'All your old data can still be viewed, but new entries are locked.\n'
            'Turn ON Internet to send a renewal request or check Admin renewal approval.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                if (phone.isNotEmpty) {
                  await submitOnlineRequest(context, phone, isRenewal: true);
                }
              },
              child: const Text('Send Request'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(dialogContext);
                if (phone.isNotEmpty) {
                  await syncAndVerifyOnlineActivation(
                    context,
                    phone,
                    showMessages: true,
                  );
                }
              },
              child: const Text('Check Approval'),
            ),
          ],
        );
      },
    );
  }

  static Future<bool> _writeRemoteValue(String key, String value) async {
    final encoded = Uri.encodeComponent(value);
    return _SimpleHttp.postRaw(
      '$kActivationSyncBaseUrl/updateVal/$key/$encoded',
    );
  }

  static Future<String?> _readRemoteValue(String key) async {
    final raw = await _SimpleHttp.getRaw('$kActivationSyncBaseUrl/getVal/$key');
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
        final updated =
            decoded.map((e) => e.toString()).where((p) => p != phone).toList();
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
        return decoded
            .map((e) => e.toString())
            .where((p) => p.length == 10)
            .toList();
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
    final hasNet = await hasInternetConnection();
    if (!hasNet) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Turn ON Internet to send activation/renewal request.'),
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
          const SnackBar(
              content: Text('Server not responding. Try again later.')),
        );
      }
      return false;
    }
    await _addPhoneToPendingList(cleanPhone);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUserPhone, cleanPhone);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isRenewal
                ? 'Renewal request sent to Admin! Once Admin sets new Expiry & OK, tap Check Approval.'
                : 'Request sent to Admin! Once Admin sets Expiry & OK, tap Check Approval.',
          ),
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
            content: Text(
                'Turn ON Internet to check activation/renewal status with Admin!'),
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
            const SnackBar(
                content: Text('Waiting for Admin approval & Expiry Date...')),
          );
        }
        return false;
      }
      final expiryDt = parseExpiryDate(expiryStr);
      if (expiryDt == null || DateTime.now().isAfter(expiryDt)) {
        if (showMessages && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Expiry date (${formatExpiryDisplay(expiryStr)}) has passed.'),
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
              'Active until ${formatExpiryDisplay(expiryStr)}! You can now use the app offline.',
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
      final alreadyToday = await isAdminSecretVerifiedToday();
      if (!alreadyToday) {
        final ok = await promptAdminSecretCode(context);
        if (!ok || !context.mounted) return;
      }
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
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.bold),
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
                              const SnackBar(
                                  content: Text(
                                      'Enter valid 10-digit mobile number')),
                            );
                            return;
                          }
                          final dt = parseExpiryDate(exp);
                          if (exp.length != 8 || dt == null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                      'Enter valid Expiry Date (DD-MM-YYYY)')),
                            );
                            return;
                          }
                          if (DateTime.now().isAfter(dt)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                      'Expiry date must be in the future')),
                            );
                            return;
                          }
                          if (!await hasInternetConnection()) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Turn ON Internet to approve user activation!'),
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
                          final ok = await _writeRemoteValue(
                              '${_kStorePrefix}user_$p', payload);
                          if (!ok) {
                            setDialogState(() => saving = false);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'Approval failed. Check Internet!')),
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
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('OK'),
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
    String savedAnswer = '';

    final initialCleanPhone = cleanDigits(targetPhone);
    if (initialCleanPhone.length == 10) {
      final q = await getSavedSecurityQuestionForPhone(initialCleanPhone);
      if (q.isNotEmpty) activeQuestion = q;
      savedAnswer = await getSavedSecurityAnswerForPhone(initialCleanPhone);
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
                    const Text(
                      'Verify your mobile number and security question answer to reset PIN.',
                      style: TextStyle(fontSize: 13, color: Colors.black54),
                    ),
                    const SizedBox(height: 12),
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
                          final a = await getSavedSecurityAnswerForPhone(p);
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              activeQuestion = q.isNotEmpty
                                  ? q
                                  : kDefaultSecurityQuestions.first;
                              savedAnswer = a;
                            });
                          }
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Security Question:',
                      style:
                          TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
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
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w500),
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
                        const SnackBar(
                            content:
                                Text('Enter valid 10-digit mobile number!')),
                      );
                      return;
                    }
                    final existingPin = await getSavedSecurityPinForPhone(p);
                    if (existingPin.length != 6) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text(
                                'No PIN setup found for this mobile number!')),
                      );
                      return;
                    }
                    if (givenAnswer.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content:
                                Text('Enter your security question answer!')),
                      );
                      return;
                    }
                    final currentSavedAnswer =
                        await getSavedSecurityAnswerForPhone(p);
                    if (currentSavedAnswer.isNotEmpty &&
                        givenAnswer != currentSavedAnswer) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text('Security answer is incorrect!')),
                      );
                      return;
                    }
                    if (newPin.length != 6) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text('New PIN must be exactly 6 digits!')),
                      );
                      return;
                    }
                    if (newPin != confirmPin) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text(
                                'New PIN and Confirm PIN do not match!')),
                      );
                      return;
                    }
                    if (currentSavedAnswer.isEmpty) {
                      await saveSecurityQuestionAndAnswerForPhone(
                          p, activeQuestion, givenAnswer);
                    }
                    await saveSecurityPinForPhone(p, newPin);
                    resetDone = true;
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text(
                                '6-Digit PIN reset successfully! Login now.')),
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
      if (phone.isNotEmpty) {
        _phoneCtrl.text = phone;
      }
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
      setState(() {
        _savedPinForCurrentPhone = pin;
      });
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
      final alreadyToday = await ActivationHelper.isAdminSecretVerifiedToday();
      if (!alreadyToday) {
        final secretOk = await ActivationHelper.promptAdminSecretCode(context);
        if (!mounted) return;
        if (!secretOk) {
          setState(
              () => _errorText = 'Admin Secret Code required to login as Admin.');
          return;
        }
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

  Future<void> _handleAdminPanel() async {
    final phone = ActivationHelper.cleanDigits(_phoneCtrl.text);
    if (phone.length == 10) {
      await ActivationHelper.saveUserPhone(phone);
    }
    if (!mounted) return;
    await ActivationHelper.showAdminApprovalPanel(
      context,
      initialPhone: phone,
      requireSecretCode: true,
    );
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
        actions: [
          IconButton(
            tooltip: 'Admin Panel',
            icon: const Icon(Icons.admin_panel_settings),
            onPressed: _handleAdminPanel,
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
                              child: Text(
                                q,
                                overflow: TextOverflow.ellipsis,
                              ),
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
  bool _submitting = false;
  bool _checking = false;
  String _statusText =
      'Enter your 10-digit mobile number and tap Send Request with Internet ON.';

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

  Future<void> _sendRequest() async {
    final phone = ActivationHelper.cleanDigits(_phoneCtrl.text);
    setState(() => _submitting = true);
    final ok = await ActivationHelper.submitOnlineRequest(context, phone);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (ok) {
        _statusText =
            'Request sent for $phone. After Admin sets Expiry Date & approves, tap Check Approval.';
      }
    });
  }

  Future<void> _checkApproval() async {
    final phone = ActivationHelper.cleanDigits(_phoneCtrl.text);
    setState(() => _checking = true);
    final approved = await ActivationHelper.syncAndVerifyOnlineActivation(
      context,
      phone,
      showMessages: true,
    );
    if (!mounted) return;
    setState(() => _checking = false);
    if (approved) {
      _openDashboard();
    } else {
      setState(() {
        _statusText =
            'Pending approval or Internet OFF. Once approved, you can use the app offline until expiry.';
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Account Activation'),
        backgroundColor: Colors.green.shade700,
        foregroundColor: Colors.white,
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Admin Approval Panel',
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
                      Icons.phonelink_lock,
                      size: 30,
                      color: Colors.green.shade700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Mobile Activation Request',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'No activation code needed. Keep Internet ON while sending request, approving, and syncing expiry date.',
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
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: _submitting ? null : _sendRequest,
                      icon: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send),
                      label: const Text(
                        'Send Request',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: _checking ? null : _checkApproval,
                      icon: _checking
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.verified),
                      label: const Text(
                        'Check Approval & Activate',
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
                      style: const TextStyle(fontSize: 12.5, color: Colors.black87),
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