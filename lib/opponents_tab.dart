import 'package:flutter/material.dart';
import 'package:core_app/main_clean.dart';

class OpponentsTab extends StatelessWidget {
  const OpponentsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text('Opponents Tab - Basic Implementation'),
    );
  }
}

// Extension for showing snackbars
extension OpponentsContextExtensions on BuildContext {
  void showOpponentsSnackBar({
    required String message,
    Color backgroundColor = Colors.blue,
    Duration duration = const Duration(seconds: 3),
  }) {
    ScaffoldMessenger.of(this).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
        duration: duration,
      ),
    );
  }
}
