// App shell after login: Home + Me tabs.
//
// Home keeps balances, sending and history. Me keeps the profile
// (name + display picture), settings and legal pages. IndexedStack
// keeps the Home tab alive (its balance timer keeps running) while
// the user looks at Me.

import 'package:flutter/material.dart';

import 'home_screen.dart';
import 'me_screen.dart';

class MainScreen extends StatefulWidget {
  final VoidCallback onWalletDeleted;

  const MainScreen({super.key, required this.onWalletDeleted});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(onWalletDeleted: widget.onWalletDeleted),
          MeScreen(onWalletDeleted: widget.onWalletDeleted),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (index) => setState(() => _index = index),
        selectedItemColor: Colors.teal,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person),
            label: 'Me',
          ),
        ],
      ),
    );
  }
}
