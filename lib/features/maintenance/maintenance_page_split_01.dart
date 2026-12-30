part of 'maintenance_page.dart';

class MaintenancePage extends StatefulWidget {
  const MaintenancePage({
    super.key,
    required this.store,
    this.releaseCatalog,
  });

  final ApplicationSession store;
  final WindowsReleaseCatalogService? releaseCatalog;

  @override
  State<MaintenancePage> createState() => _MaintenancePageState();
}
