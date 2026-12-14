import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

class PickedFileContent {
  const PickedFileContent({
    required this.name,
    required this.extension,
    required this.bytes,
  });

  final String name;
  final String? extension;
  final Uint8List bytes;
}

Future<PickedFileContent?> pickSingleImageContent() =>
    _pickSingleContent(type: FileType.image);

Future<PickedFileContent?> pickSingleDocumentContent({
  required List<String> allowedExtensions,
}) => _pickSingleContent(
  type: FileType.custom,
  allowedExtensions: allowedExtensions,
);

Future<PickedFileContent?> _pickSingleContent({
  required FileType type,
  List<String>? allowedExtensions,
}) async {
  final file = await FilePicker.pickFile(
    type: type,
    allowedExtensions: allowedExtensions,
  );
  if (file == null) return null;

  return PickedFileContent(
    name: file.name,
    extension: file.extension,
    bytes: await file.readAsBytes(),
  );
}
