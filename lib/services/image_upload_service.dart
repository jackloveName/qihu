import 'dart:io';
import 'dart:typed_data';

import '../config/app_config.dart';
import 'api/api_client.dart';
import 'api/api_settings.dart';

class ImageUploadService {
  ImageUploadService(this._api);

  final ApiClient _api;

  Future<String> uploadLocalPath(String path, {required String token}) async {
    final file = File(path);
    if (!await file.exists()) throw StateError('本地图片不存在');
    return uploadBytes(
      await file.readAsBytes(),
      fileName: path.split(Platform.pathSeparator).last,
      token: token,
    );
  }

  Future<String> uploadBytes(
    Uint8List bytes, {
    required String fileName,
    required String token,
  }) async {
    final signResult = await _api.get(
      '/mall_biz/ua/oss/get_batch_pre_sign_url',
      query: {'fileNames': fileName},
      token: token,
      timeout: ApiSettings.configTimeout,
    );
    final signed = _firstSignedFile(signResult);
    final presignUrl = signed?['preSignUrl']?.toString() ?? '';
    if (presignUrl.isEmpty) {
      throw const FormatException('获取图片上传地址失败');
    }

    final remoteName = signed?['fileName']?.toString() ?? fileName;
    final directory = signed?['dir']?.toString() ?? '';
    final extension = fileName.split('.').last.toLowerCase();
    final contentType = switch (extension) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      _ => throw StateError('不支持上传 .$extension 格式的图片'),
    };
    await _api.putExternal(presignUrl, bytes: bytes, contentType: contentType);

    final remotePath = '/${directory.trim()}/$remoteName'.replaceAll(
      RegExp(r'/+'),
      '/',
    );
    await _api.post(
      '/mall_biz/attach_file/save_to_platform',
      token: token,
      body: [
        {
          'type': 1,
          'fileType': extension == 'jpeg' ? 'jpg' : extension,
          'fileName': remoteName,
          'filePath': remotePath,
          'fileSize': bytes.length,
        },
      ],
    );
    return AppConfig.resourceBaseUrl.isEmpty
        ? remotePath
        : '${AppConfig.resourceBaseUrl}$remotePath';
  }

  Map<String, Object?>? _firstSignedFile(Object? value) {
    Object? candidate = value;
    if (candidate is List && candidate.isNotEmpty) candidate = candidate.first;
    if (candidate is Map && candidate['list'] is List) {
      final list = candidate['list'] as List;
      candidate = list.isEmpty ? null : list.first;
    }
    if (candidate is! Map) return null;
    return candidate.map((key, value) => MapEntry(key.toString(), value));
  }
}
