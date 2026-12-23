import 'dart:convert';
import 'package:aura_sense/data/gateway.dart';
import 'package:aura_sense/data/models.dart';

class TestVault extends Vault {
  Settings? settings;
  String json = '[]';
  final cached = <String, String>{};
  int alerts = 0;
  @override
  Future<Settings?> read() async => settings;
  @override
  Future<void> save(Settings s) async {
    settings = s;
  }

  @override
  Future<void> writeDemos(List<Session> data) async {
    json = jsonEncode(data);
  }

  @override
  Future<List<Session>> demos() async => [
    for (final j in jsonDecode(json)) Session.fromJson(j, detail: true),
  ];
  @override
  Future<List<Session>> readHistory(Settings s) async => [
    for (final item in jsonDecode(cached[historyKey(s)] ?? '[]'))
      Session.fromJson(item),
  ];
  @override
  Future<void> writeHistory(Settings s, List<Session> data) async {
    cached[historyKey(s)] = jsonEncode(
      data.map((item) => item.toJson()).toList(),
    );
  }

  @override
  Future<void> alert() async {
    alerts++;
  }
}
