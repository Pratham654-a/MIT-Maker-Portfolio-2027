import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_config.dart';

Future<bool> isVaultFile(Directory base, File file) async {
  final vaultName = AppConfig.current.documentVaultDirectoryName;
  final vault = Directory(p.join(base.path, vaultName));
  if (!p.isAbsolute(file.path) ||
      !p.isWithin(
        p.normalize(vault.absolute.path),
        p.normalize(file.absolute.path),
      ) ||
      !await file.exists()) {
    return false;
  }
  final root = await base.resolveSymbolicLinks();
  final resolvedVault = await vault.resolveSymbolicLinks();
  return p.equals(resolvedVault, p.join(root, vaultName)) &&
      p.isWithin(resolvedVault, await file.resolveSymbolicLinks());
}

Future<void> openVaultDocument(BuildContext context, String path) async {
  if (AppConfig.current.isEvaluation) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'External viewers are disabled for evaluation documents.',
        ),
      ),
    );
    return;
  }
  try {
    final file = File(path);
    if (!await isVaultFile(await getApplicationDocumentsDirectory(), file)) {
      throw StateError('Unavailable');
    }
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Open in another app?'),
        content: const Text(
          'The viewer will have access to this document. Choose a trusted app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final result = await OpenFilex.open(path);
    if (result.type == ResultType.done) return;
  } catch (_) {
    // Do not display file paths or platform exceptions.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Unable to open document. Check the file and viewer.'),
      ),
    );
  }
}
