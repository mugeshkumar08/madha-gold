class AppConfig {
  /// Override at build/run time if your API host differs from the default, e.g.
  /// `flutter run --dart-define=API_BASE_URL=https://your-api.example.com`
  /// (no trailing slash). Must be the same Node server that uses your MySQL DB.
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://mathagoldapi.haviontechnologies.com',
  );
  static const List<String> loginPaths = <String>[
    '/api/auth/login',
    '/auth/login',
  ];
  static const String salesBasePath = '/api/sales';
  static const String productTypesPath = '/api/product-types';
  static const String ordersBasePath = '/api/orders';
  static const String chitBasePath = '/api/chit';
  static const String oldBalanceBasePath = '/api/old-balance';
  static const String expensesBasePath = '/api/expenses';
  static const String expenseCategoriesBasePath = '/api/expense-categories';
  static const String suppliersBasePath = '/api/suppliers';
  static const String metalRatesBasePath = '/api/metal-rates';
  /// Store cash/online totals (GET read; POST add/reduce — admin on server).
  static const String balanceBasePath = '/api/balance';
}
