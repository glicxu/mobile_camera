/// Rebase iOS private-photo paths when an app update moves its data container.
String restorePrivatePhotoPath(String storedPath, String? currentDirectory) {
  if (currentDirectory == null) return storedPath;
  const marker = '/Library/Application Support/Dali/';
  final index = storedPath.lastIndexOf(marker);
  if (index < 0) return storedPath;
  final filename = storedPath.substring(index + marker.length);
  if (filename.contains('/') ||
      filename.contains('\\') ||
      !(filename.startsWith('photo-') || filename.startsWith('import-'))) {
    return storedPath;
  }
  return '$currentDirectory/$filename';
}
