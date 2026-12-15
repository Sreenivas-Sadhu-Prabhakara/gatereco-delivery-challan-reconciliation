import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/book_repository.dart';
import 'data/book_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the device will not give the app its own storage, the register still
  // opens and still reconciles; it just cannot be kept. The store reports
  // that and the gate screen shows it, rather than the app refusing to start.
  BookRepository repository;
  try {
    repository = BookRepository(await SharedPreferences.getInstance());
  } on Exception {
    repository = BookRepository.unavailable();
  }

  runApp(GateRecoApp(store: BookStore(repository)));
}

class GateRecoApp extends StatefulWidget {
  const GateRecoApp({required this.store, super.key});

  final BookStore store;

  @override
  State<GateRecoApp> createState() => _GateRecoAppState();
}

class _GateRecoAppState extends State<GateRecoApp> {
  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BookScope(
      notifier: widget.store,
      child: MaterialApp(
        title: 'GateReco',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const HomeScreen(),
      ),
    );
  }
}
