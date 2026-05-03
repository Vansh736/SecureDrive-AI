import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme.dart';

class SyncStatusIndicator extends StatelessWidget {
  final String username;

  const SyncStatusIndicator({super.key, required this.username});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      // Listen to the user's sessions to determine sync status
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(username)
          .collection('sessions')
          .snapshots(),
      builder: (context, snapshot) {
        String label = "Checking...";
        IconData icon = Icons.sync_problem;
        Color color = AppTheme.textMuted;

        if (snapshot.connectionState == ConnectionState.waiting) {
          label = "Syncing...";
          icon = Icons.sync;
          color = Colors.orange;
        } else if (snapshot.hasError) {
          label = "Offline";
          icon = Icons.cloud_off;
          color = AppTheme.dangerLight;
        } else if (snapshot.hasData) {
          label = "Synced ✅";
          icon = Icons.cloud_done;
          color = AppTheme.success;
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: color.withOpacity(0.08),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: color.withOpacity(0.2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 10, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
