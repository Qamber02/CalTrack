import 'scan_result.dart';

class AiScanEntry {
  const AiScanEntry({
    this.id,
    required this.createdAt,
    required this.imageSha256,
    required this.status,
    this.modelId,
    this.latencyMs,
    this.promptTokens,
    this.retainImage = false,
    this.thumbnailPath,
    this.resultJson,
  });

  final int? id;
  final DateTime createdAt;
  final String imageSha256;
  final ScanStatus status;
  final String? modelId;
  final int? latencyMs;
  final int? promptTokens;
  final bool retainImage;
  final String? thumbnailPath;
  final String? resultJson;

  AiScanEntry copyWith({
    int? id,
    DateTime? createdAt,
    String? imageSha256,
    ScanStatus? status,
    String? modelId,
    int? latencyMs,
    int? promptTokens,
    bool? retainImage,
    String? thumbnailPath,
    String? resultJson,
  }) {
    return AiScanEntry(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      imageSha256: imageSha256 ?? this.imageSha256,
      status: status ?? this.status,
      modelId: modelId ?? this.modelId,
      latencyMs: latencyMs ?? this.latencyMs,
      promptTokens: promptTokens ?? this.promptTokens,
      retainImage: retainImage ?? this.retainImage,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      resultJson: resultJson ?? this.resultJson,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'createdAt': createdAt.toIso8601String(),
      'imageSha256': imageSha256,
      'status': status.wire,
      'modelId': modelId,
      'latencyMs': latencyMs,
      'promptTokens': promptTokens,
      'retainImage': retainImage ? 1 : 0,
      'thumbnailPath': thumbnailPath,
    };
  }

  factory AiScanEntry.fromMap(Map<String, dynamic> map, {String? resultJson}) {
    return AiScanEntry(
      id: map['id'] as int?,
      createdAt: DateTime.parse(map['createdAt'] as String),
      imageSha256: map['imageSha256'] as String,
      status: ScanStatusX.parse(map['status'] as String?),
      modelId: map['modelId'] as String?,
      latencyMs: map['latencyMs'] as int?,
      promptTokens: map['promptTokens'] as int?,
      retainImage: map['retainImage'] == 1,
      thumbnailPath: map['thumbnailPath'] as String?,
      resultJson: resultJson,
    );
  }
}
