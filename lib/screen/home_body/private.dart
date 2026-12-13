import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/model/Response/ConversationResponse.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import '../../util/AnimatedComponents.dart';
import '../message/ConversationTile.dart';

class PrivateChat extends StatefulWidget {
  final List<ConversationResponse> chats;
  final void Function(String id, String name, IconData avatar, bool isGroup)?
      onSelectDesktopChat;

  const PrivateChat({
    super.key,
    required this.chats,
    this.onSelectDesktopChat,
  });

  @override
  State<PrivateChat> createState() => _PrivateChatState();
}

class _PrivateChatState extends State<PrivateChat>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Future<void> _refresh(BuildContext context) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    await Provider.of<ConversationProvider>(context, listen: false)
        .fetchConversations(authProvider);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final currentUserId = context.watch<AuthProvider>().currentUserId ?? "";
    final isLoading = context.watch<ConversationProvider>().isLoading;

    if (isLoading && widget.chats.isEmpty) {
      return const ConversationListSkeleton();
    }

    if (widget.chats.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline_rounded, size: 60, color: Colors.grey),
            SizedBox(height: 12),
            Text(
              "No private chats found",
              style: TextStyle(color: Colors.grey, fontSize: 16),
            ),
            SizedBox(height: 4),
            Text(
              "Start a private chat to see it here",
              style: TextStyle(color: Colors.pinkAccent, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: Colors.pinkAccent,
      onRefresh: () => _refresh(context),
      child: ListView.builder(
        key: const PageStorageKey('private_chats_list'),
        physics:
            const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(8, 56, 8, 100),
        itemCount: widget.chats.length,
        itemBuilder: (context, index) {
          return ConversationTile(
            chat: widget.chats[index],
            currentUserId: currentUserId,
            onSelectChat: widget.onSelectDesktopChat,
          );
        },
      ),
    );
  }
}
