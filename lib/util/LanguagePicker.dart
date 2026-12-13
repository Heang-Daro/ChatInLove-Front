import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../provider/AuthProvider.dart';
import '../provider/LanguageProvider.dart';

Future<void> showLanguagePickerSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => const _LanguagePickerSheetContent(),
  );
}

class _LanguagePickerSheetContent extends StatefulWidget {
  const _LanguagePickerSheetContent();

  @override
  State<_LanguagePickerSheetContent> createState() =>
      _LanguagePickerSheetContentState();
}

class _LanguagePickerSheetContentState
    extends State<_LanguagePickerSheetContent> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final langProvider = context.watch<LanguageProvider>();
    final queryLower = _query.trim().toLowerCase();
    final filtered = kSupportedAppLanguages.where((lang) {
      if (queryLower.isEmpty) return true;
      return lang.nativeName.toLowerCase().contains(queryLower) ||
          lang.englishName.toLowerCase().contains(queryLower) ||
          lang.code.toLowerCase().contains(queryLower);
    }).toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            bottom: MediaQuery.of(context).viewInsets.bottom + 12,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                langProvider.tr('choose_language'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.pinkAccent,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, color: Colors.pinkAccent),
                  hintText: langProvider.tr('search_language'),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final lang = filtered[i];
                    final selected = lang.code == langProvider.languageCode;
                    return ListTile(
                      leading: Text(
                        lang.flag,
                        style: const TextStyle(fontSize: 24),
                      ),
                      title: Text(
                        lang.nativeName,
                        style: TextStyle(
                          fontWeight:
                              selected ? FontWeight.bold : FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(lang.englishName),
                      trailing: selected
                          ? const Icon(
                              Icons.check_circle,
                              color: Colors.pinkAccent,
                            )
                          : null,
                      onTap: () async {
                        await langProvider.setLanguage(lang.code);
                        if (ctx.mounted) {
                          final auth = ctx.read<AuthProvider>();
                          if (auth.isAuthenticated) {
                            unawaited(auth.syncPreferredLanguage(lang.code));
                          }
                          Navigator.of(ctx).pop();
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LanguageSelectorButton extends StatelessWidget {
  const LanguageSelectorButton({super.key});

  @override
  Widget build(BuildContext context) {
    final langProvider = context.watch<LanguageProvider>();
    final current = langProvider.currentLanguage;
    final colors = Theme.of(context).colorScheme;

    return OutlinedButton.icon(
      onPressed: () => showLanguagePickerSheet(context),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.onSurface,
        side: BorderSide(color: colors.outlineVariant),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      icon: Text(current.flag, style: const TextStyle(fontSize: 16)),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            current.nativeName,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 2),
          const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
        ],
      ),
    );
  }
}
