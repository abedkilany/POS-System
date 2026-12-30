enum WindowsReleaseDispatch { accepted, rejected, unknown }

typedef WindowsReleaseDispatchHandler = WindowsReleaseDispatch Function(
  Uri uri,
  String filename,
);

class WindowsReleaseItem {
  const WindowsReleaseItem({
    required this.name,
    required this.url,
    this.version,
    this.build,
    this.sizeBytes,
    this.sha256,
    this.publishedAt,
  });

  final String name;
  final String url;
  final String? version;
  final int? build;
  final int? sizeBytes;
  final String? sha256;
  final DateTime? publishedAt;
}

class WindowsReleaseCatalogService {
  WindowsReleaseCatalogService({this.dispatch});

  final WindowsReleaseDispatchHandler? dispatch;

  Future<List<WindowsReleaseItem>> fetchReleases() async =>
      const <WindowsReleaseItem>[];

  WindowsReleaseDispatch download(WindowsReleaseItem item) =>
      WindowsReleaseDispatch.rejected;
}
