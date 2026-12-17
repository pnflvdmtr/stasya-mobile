class PersonalChatError implements Exception {
  const PersonalChatError(this.message);
  final String message;
}

class PersonalChatGPT {
  static final instance = PersonalChatGPT();
  bool get connected => false;
  String? get account => null;
  Map<String, String> get accounts => {};
  Future<void> load() async {}
  Future<void> signIn() async {}
  Future<void> select(String id) async {}
  Future<bool> signOut() async => true;
  Future<String> ask(
    List<Map<String, String>> turns,
    String instructions,
  ) async => throw const PersonalChatError(
    'Доступно только в тестовой версии для iPhone.',
  );
}
