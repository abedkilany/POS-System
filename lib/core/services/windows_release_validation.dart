/// Returns the resolved installer URI when release metadata is safe to hand
/// to a browser or platform launcher.
Uri? validatedWindowsReleaseUri({
  required String name,
  required String url,
}) {
  final filename = name.trim();
  final rawUrl = url.trim();
  if (filename.isEmpty ||
      filename.contains('/') ||
      filename.contains('\\') ||
      filename == '.' ||
      filename == '..' ||
      !filename.toLowerCase().endsWith('.exe')) {
    return null;
  }
  final parsed = Uri.tryParse(rawUrl);
  if (parsed == null || rawUrl.isEmpty) return null;
  final uri = Uri.base.resolveUri(parsed);
  if (!const <String>{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.pathSegments.isEmpty ||
      !uri.pathSegments.last.toLowerCase().endsWith('.exe')) {
    return null;
  }
  return uri;
}
