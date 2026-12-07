class LmsCredentialVault {
  LmsCredentialVault._();
  static final LmsCredentialVault instance = LmsCredentialVault._();

  String? _enrollment;
  String? _password;
  String? _campus;

  bool get hasCredentials =>
      (_enrollment?.isNotEmpty ?? false) &&
      (_password?.isNotEmpty ?? false) &&
      (_campus?.isNotEmpty ?? false);

  String? get enrollment => _enrollment;
  String? get password => _password;

  /// The campus <option value>, for example '1' for Islamabad E-8.
  String? get campus => _campus;

  void remember({
    required String enrollment,
    required String password,
    required String campus,
  }) {
    _enrollment = enrollment;
    _password = password;
    _campus = campus;
  }

  void clear() {
    _enrollment = null;
    _password = null;
    _campus = null;
  }
}
