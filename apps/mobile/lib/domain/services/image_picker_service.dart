import 'dart:io';

import 'package:image_picker/image_picker.dart';

/// 이미지 선택 기능을 추상화하는 서비스.
/// UI 위젯에서 ImagePicker 인스턴스를 직접 들고 있지 않도록 한다.
class ImagePickerService {
  final ImagePicker _picker;

  const ImagePickerService(this._picker);

  /// 단일 이미지를 선택한다.
  Future<File?> pickSingleImage(
    ImageSource source, {
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  }) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
    );
    return picked != null ? File(picked.path) : null;
  }

  /// 갤러리에서 다중 이미지를 선택한다.
  Future<List<File>> pickMultiImage({int? imageQuality}) async {
    final picked = await _picker.pickMultiImage(imageQuality: imageQuality);
    return picked.map((xfile) => File(xfile.path)).toList();
  }

  /// 갤러리에서 단일 이미지를 선택한다.
  Future<File?> pickFromGallery({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  }) => pickSingleImage(
    ImageSource.gallery,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    imageQuality: imageQuality,
  );

  /// 칩 사진을 촬영한다.
  Future<File?> pickFromCamera({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  }) => pickSingleImage(
    ImageSource.camera,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    imageQuality: imageQuality,
  );
}
