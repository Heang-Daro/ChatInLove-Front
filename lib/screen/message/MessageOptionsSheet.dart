import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/provider/LanguageProvider.dart';
import 'package:love_in_chat/util/voice_transcription_helper.dart';
import '../../util/AnimatedComponents.dart';

/// Opens a menu anchored directly next to the message bubble.
class MessageOptionsSheet {
  static Future<void> showOptions({
    required BuildContext context,
    required MessageResponse message,
    required bool isMe,
    required VoidCallback onStartEditing,
    VoidCallback? onReply,
  }) async {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return;
    }

    final box = renderObject;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final lang = context.read<LanguageProvider>();
    final isText = message.type == MessageType.TEXT;
    final isVoice = message.type == MessageType.VOICE;

    final action = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'close',
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 150),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (dialogCtx, animation, secondaryAnimation) {
        final media = MediaQuery.of(dialogCtx);
        final safe = EdgeInsets.fromLTRB(
          8,
          media.padding.top + 8,
          8,
          media.padding.bottom + media.viewInsets.bottom + 8,
        );

        return CustomSingleChildLayout(
          delegate: _MenuPosition(anchor, isMe, safe),
          child: _MenuContent(
            message: message,
            isMe: isMe,
            isText: isText,
            isVoice: isVoice,
            lang: lang,
          ),
        );
      },
    );

    if (action == null || !context.mounted) return;

    if (action.startsWith('react:')) {
      final emoji = action.split(':')[1];
      final authProvider = context.read<AuthProvider>();
      final convoProvider = context.read<ConversationProvider>();
      convoProvider.toggleReaction(authProvider, message.id, emoji);
    } else if (action == 'reply') {
      if (onReply != null) {
        onReply();
      } else {
        final convoProvider = context.read<ConversationProvider>();
        convoProvider.setReplyingToMessage(message);
      }
    } else if (action == 'copy') {
      Clipboard.setData(ClipboardData(text: message.displayContent));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(lang.tr('copied_to_clipboard')),
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    } else if (action == 'edit') {
      onStartEditing();
    } else if (action == 'transcribe_voice') {
      VoiceTranscriptionHelper.transcribeAndShow(context, message);
    } else if (action == 'delete_me') {
      final convoProvider = context.read<ConversationProvider>();
      convoProvider.deleteMessageLocally(message.id);
    } else if (action == 'delete_everyone') {
      _confirmDeleteForEveryone(context, message);
    }
  }

  static void _confirmDeleteForEveryone(
    BuildContext context,
    MessageResponse message,
  ) {
    final lang = context.read<LanguageProvider>();
    AnimatedDialog.show(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          lang.tr('delete_for_everyone'),
          style: const TextStyle(fontWeight: FontWeight.bold, height: 1.35),
        ),
        content: const Text(
          'Are you sure you want to delete this message for everyone? This action cannot be undone.',
          style: TextStyle(height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(
              lang.tr('cancel'),
              style: const TextStyle(height: 1.35),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              final authProvider = context.read<AuthProvider>();
              final convoProvider = context.read<ConversationProvider>();
              final success = await convoProvider.deleteMessage(
                authProvider,
                message.id,
              );
              if (!context.mounted) return;
              if (!success) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Failed to delete message. Please try again.'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
              }
            },
            child: Text(
              lang.tr('remove'),
              style: const TextStyle(color: Colors.white, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuPosition extends SingleChildLayoutDelegate {
  _MenuPosition(this.anchor, this.isMe, this.safe);

  final Rect anchor;
  final bool isMe;
  final EdgeInsets safe;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: 280,
        maxWidth: 280,
        maxHeight: constraints.maxHeight - safe.vertical,
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    var top = anchor.bottom + 8;
    if (top + child.height > size.height - safe.bottom) {
      top = anchor.top - child.height - 8;
    }
    top = top.clamp(safe.top, size.height - safe.bottom - child.height);

    var left = isMe ? anchor.right - child.width : anchor.left;
    left = left.clamp(safe.left, size.width - safe.right - child.width);

    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_MenuPosition old) =>
      old.anchor != anchor || old.isMe != isMe || old.safe != safe;
}

class _MenuContent extends StatelessWidget {
  final MessageResponse message;
  final bool isMe;
  final bool isText;
  final bool isVoice;
  final LanguageProvider lang;

  const _MenuContent({
    required this.message,
    required this.isMe,
    required this.isText,
    required this.isVoice,
    required this.lang,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget actionTile(
      IconData icon,
      Color iconColor,
      String label,
      String value, {
      Color? labelColor,
    }) {
      return Material(
        color: Colors.transparent,
        child: ListTile(
          dense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          leading: Icon(icon, size: 20, color: iconColor),
          title: Text(
            label,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: labelColor ?? colorScheme.onSurface,
              height: 1.35,
            ),
          ),
          onTap: () => Navigator.pop(context, value),
        ),
      );
    }

    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(20),
      color: isDark
          ? colorScheme.surface
          : Colors.white.withValues(alpha: 0.96),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Emoji Quick Reactions
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final emoji in ['❤️', '👍', '😂', '😮', '😢', '🙏'])
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => Navigator.pop(context, 'react:$emoji'),
                        child: SizedBox(
                          width: 42,
                          height: 44,
                          child: Center(
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.3),
              ),

              // 1. Reply
              actionTile(
                Icons.reply_rounded,
                const Color(0xFF16A34A),
                lang.tr('reply'),
                'reply',
              ),

              // 2. Edit (if text and isMe)
              if (isMe && isText) ...[
                Divider(
                  height: 1,
                  indent: 52,
                  endIndent: 16,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.25),
                ),
                actionTile(
                  Icons.edit_rounded,
                  Colors.blueAccent,
                  lang.tr('edit_message'),
                  'edit',
                ),
              ],

              // 3. Copy Text (if text)
              if (isText) ...[
                Divider(
                  height: 1,
                  indent: 52,
                  endIndent: 16,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.25),
                ),
                actionTile(
                  Icons.copy_rounded,
                  const Color(0xFF2563EB),
                  lang.tr('copy_text'),
                  'copy',
                ),
              ],

              // Convert Voice to Text (if voice)
              if (isVoice) ...[
                Divider(
                  height: 1,
                  indent: 52,
                  endIndent: 16,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.25),
                ),
                actionTile(
                  Icons.subtitles_rounded,
                  Colors.purpleAccent,
                  lang.tr('convert_voice_to_text'),
                  'transcribe_voice',
                ),
              ],

              // 4. Delete for me
              Divider(
                height: 1,
                indent: 52,
                endIndent: 16,
                color: colorScheme.outlineVariant.withValues(alpha: 0.25),
              ),
              actionTile(
                Icons.delete_outline_rounded,
                colorScheme.onSurfaceVariant,
                lang.tr('delete_for_me'),
                'delete_me',
              ),

              // 5. Delete for everyone (if isMe)
              if (isMe) ...[
                Divider(
                  height: 1,
                  indent: 52,
                  endIndent: 16,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.25),
                ),
                actionTile(
                  Icons.delete_forever_rounded,
                  colorScheme.error,
                  lang.tr('delete_for_everyone'),
                  'delete_everyone',
                  labelColor: colorScheme.error,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
