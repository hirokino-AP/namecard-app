// lib/services/call_contact_service.dart
//
// 【役割】
//   電話をかける直前に、相手をiPhoneの連絡先へ登録する。
//   折り返しの着信で、相手の名前が表示されるようにするため。
//
// 【ルール】
//   - 登録するのは、アプリから発信した相手だけ
//   - 登録する番号は、携帯電話と会社電話（FAXは登録しない）
//   - 保存先は「このiPhone内」のみ。見つからなければ何も登録しない
//     （iCloudなど同期される保存先には書き込まない）
//   - 登録した番号は shared_preferences に印を残し、二重登録しない
//     （DBのテーブルは変更しない）

import 'package:flutter_contacts/flutter_contacts.dart' as fc;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/business_card.dart';

enum ContactRegisterStatus {
  registered,
  alreadyRegistered,
  noNumber,
  noPermission,
  noLocalAccount,
  error,
}

class ContactRegisterResult {
  final ContactRegisterStatus status;
  final String detail;
  const ContactRegisterResult(this.status, [this.detail = '']);
}

class CallContactService {
  // ★要実機確認：iOSで「このiPhone内」がこの type で返るか
  static const String _localAccountType = 'DeviceLocal';
  static const String _prefix = 'call_contact_';

  static String _digits(String s) => s.replaceAll(RegExp(r'[^0-9+]'), '');

  static Future<ContactRegisterResult> registerBeforeCall(
      BusinessCard card) async {
    try {
      final mobile = card.mobilePhone.trim();
      final office = card.phone.trim();
      final keys = <String>[];
      for (final n in [mobile, office]) {
        final d = _digits(n);
        if (d.isNotEmpty) keys.add('$_prefix$d');
      }
      if (keys.isEmpty) {
        return const ContactRegisterResult(ContactRegisterStatus.noNumber);
      }

      final prefs = await SharedPreferences.getInstance();
      if (keys.any((k) => prefs.containsKey(k))) {
        return const ContactRegisterResult(
            ContactRegisterStatus.alreadyRegistered);
      }

      final perm = await fc.FlutterContacts.permissions
          .request(fc.PermissionType.readWrite);
      if (perm != fc.PermissionStatus.granted) {
        return const ContactRegisterResult(ContactRegisterStatus.noPermission);
      }

      final accounts = await fc.FlutterContacts.accounts.getAll();
      fc.Account? local;
      for (final a in accounts) {
        if (a.type == _localAccountType) {
          local = a;
          break;
        }
      }
      if (local == null) {
        final info = accounts.map((a) => '${a.name} / ${a.type}').join('\n');
        return ContactRegisterResult(
            ContactRegisterStatus.noLocalAccount, info);
      }

      final hasOrg = card.company.isNotEmpty ||
          card.department.isNotEmpty ||
          card.title.isNotEmpty;
      final contact = fc.Contact(
        name: fc.Name(last: card.name),
        phones: [
          if (mobile.isNotEmpty)
            fc.Phone(number: mobile, label: const fc.Label(fc.PhoneLabel.mobile)),
          if (office.isNotEmpty)
            fc.Phone(number: office, label: const fc.Label(fc.PhoneLabel.work)),
        ],
        organizations: [
          if (hasOrg)
            fc.Organization(
              name: card.company,
              departmentName: card.department,
              jobTitle: card.title,
            ),
        ],
      );

      final id = await fc.FlutterContacts.create(contact, account: local);
      for (final k in keys) {
        await prefs.setString(k, id);
      }
      return ContactRegisterResult(ContactRegisterStatus.registered, id);
    } catch (e) {
      return ContactRegisterResult(ContactRegisterStatus.error, '$e');
    }
  }
}
