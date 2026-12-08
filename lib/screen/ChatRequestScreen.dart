import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/util/DateTimeHelper.dart';

class ChatRequestScreen extends StatefulWidget {
  const ChatRequestScreen({super.key});

  @override
  State<ChatRequestScreen> createState() => _ChatRequestScreenState();
}

class _ChatRequestScreenState extends State<ChatRequestScreen> {
  // Tracks conversations currently being actioned to disable their buttons.
  final Set<String> _processing = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final auth = context.read<AuthProvider>();
      context.read<ConversationProvider>().fetchPendingRequests(auth);
    });
  }

  Future<void> _accept(ConversationResponse request) async {
    setState(() => _processing.add(request.id));
    final auth = context.read<AuthProvider>();
    final ok = await context.read<ConversationProvider>().acceptRequest(
      auth,
      request.id,
    );
    if (!mounted) return;
    setState(() => _processing.remove(request.id));
    final lang = context.read<LanguageProvider>();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? lang.tr('request_accepted') : 'Could not accept request.',
        ),
        backgroundColor: ok ? Colors.green : Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _reject(ConversationResponse request) async {
    setState(() => _processing.add(request.id));
    final auth = context.read<AuthProvider>();
    final ok = await context.read<ConversationProvider>().rejectRequest(
      auth,
      request.id,
    );
    if (!mounted) return;
    setState(() => _processing.remove(request.id));
    final lang = context.read<LanguageProvider>();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? lang.tr('request_declined') : 'Could not decline request.',
        ),
        backgroundColor: ok ? Colors.grey : Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<LanguageProvider>();
    return Consumer2<AuthProvider, ConversationProvider>(
      builder: (context, auth, convo, _) {
        final requests = convo.incomingRequests;

        if (convo.isLoading) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.pinkAccent),
          );
        }

        if (requests.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.mark_chat_unread_outlined,
                  size: 56,
                  color: Colors.pinkAccent,
                ),
                const SizedBox(height: 12),
                Text(
                  lang.tr('no_pending_requests'),
                  style: const TextStyle(color: Colors.pinkAccent, fontSize: 16),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          itemCount: requests.length,
          padding: const EdgeInsets.all(8),
          itemBuilder: (context, index) {
            final request = requests[index];
            final processing = _processing.contains(request.id);

            // Find the requester's display name from the members list.
            final requesterMember = request.members
                .where((m) => m.userId == request.requesterId)
                .firstOrNull;
            final displayName =
                requesterMember?.username ?? request.name ?? 'Unknown';

            // Last message preview or a default invite text.
            final preview = request.lastMessage?.content.isNotEmpty == true
                ? request.lastMessage!.previewText
                : lang.tr('wants_to_chat');

            final timeAgo = request.createdAt == null
                ? ''
                : DateTimeHelper.formatTimeAgo(
                    request.createdAt,
                    datePattern: 'd/M/yyyy',
                  );

            return Card(
              elevation: 2,
              margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.pinkAccent,
                  child: Text(
                    displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                title: Text(
                  displayName,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (timeAgo.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        timeAgo,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ],
                ),
                isThreeLine: true,
                trailing: processing
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.pinkAccent,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: lang.tr('accept'),
                            icon: const Icon(
                              Icons.check_circle,
                              color: Colors.green,
                            ),
                            onPressed: () => _accept(request),
                          ),
                          IconButton(
                            tooltip: lang.tr('decline'),
                            icon: const Icon(
                              Icons.cancel,
                              color: Colors.redAccent,
                            ),
                            onPressed: () => _reject(request),
                          ),
                        ],
                      ),
              ),
            );
          },
        );
      },
    );
  }
}
