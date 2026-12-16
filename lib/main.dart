import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'screens_chat.dart';
import 'screens_code.dart';
import 'screens_connect.dart';
import 'screens_settings.dart';
import 'store.dart';
import 'ui_helpers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = AppStore();
  final docs = await getApplicationDocumentsDirectory();
  await store.load(Directory('${docs.path}/pocketagent'));
  runApp(PocketAgentApp(store: store));
}

class PocketAgentApp extends StatelessWidget {
  const PocketAgentApp({super.key, required this.store});
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        const seed = Brand.violet;
        return MaterialApp(
          title: 'PocketAgent',
          debugShowCheckedModeBanner: false,
          themeMode: switch (store.themeMode) {
            'light' => ThemeMode.light,
            'system' => ThemeMode.system,
            _ => ThemeMode.dark,
          },
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
                seedColor: seed, brightness: Brightness.light),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
                seedColor: seed, brightness: Brightness.dark),
            scaffoldBackgroundColor: Brand.ink,
          ),
          home: HomeShell(store: store),
        );
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.store});
  final AppStore store;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final l = L10n(store.language);
    final pages = [
      ChatsScreen(store: store),
      CodeScreen(store: store),
      AgentsScreen(store: store),
      ConnectorsScreen(store: store),
      SettingsScreen(store: store),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.chat_bubble_outline),
              label: l.t('chats')),
          NavigationDestination(
              icon: const Icon(Icons.code), label: l.t('code')),
          NavigationDestination(
              icon: const Icon(Icons.smart_toy_outlined),
              label: l.t('agents')),
          NavigationDestination(
              icon: const Icon(Icons.hub_outlined),
              label: l.t('connectors')),
          NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              label: l.t('settings')),
        ],
      ),
    );
  }
}
