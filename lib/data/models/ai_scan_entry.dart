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
    this.completionTokens,
    this.providerId,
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

  /// Input tokens the provider billed. Null when it reported no usage block —
  /// distinct from zero, which would claim the scan was free.
  final int? promptTokens;

  /// Output tokens the provider billed, at a different rate to [promptTokens].
  final int? completionTokens;

  /// Which provider answered, as [AiProviderX.id]. Recorded because the model
  /// name alone cannot attribute a scan to the key whose quota it spent, and
  /// with a fallback chain the answering provider is not always the preferred
  /// one.
  final String? providerId;

  final bool retainImage;
  final String? thumbnailPath;
  final String? resultJson;

  /// The token counts as one value, for summing.
  TokenUsage get usage => TokenUsage(
        promptTokens: promptTokens,
        completionTokens: completionTokens,
      );

  AiScanEntry copyWith({
    int? id,
    DateTime? createdAt,
    String? imageSha256,
    ScanStatus? status,
    String? modelId,
    int? latencyMs,
    int? promptTokens,
    int? completionTokens,
    String? providerId,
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
      completionTokens: completionTokens ?? this.completionTokens,
      providerId: providerId ?? this.providerId,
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
      'completionTokens': completionTokens,
      'providerId': providerId,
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
      completionTokens: map['completionTokens'] as int?,
      providerId: map['providerId'] as String?,
      retainImage: map['retainImage'] == 1,
      thumbnailPath: map['thumbnailPath'] as String?,
      resultJson: resultJson,
    );
  }
}
