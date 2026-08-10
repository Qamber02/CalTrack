enum ChatRole { system, user, assistant }

class ChatMessage {
  const ChatMessage({
    this.id,
    required this.createdAt,
    required this.role,
    required this.content,
  });

  final int? id;
  final DateTime createdAt;
  final ChatRole role;
  final String content;

  ChatMessage copyWith({
    int? id,
    DateTime? createdAt,
    ChatRole? role,
    String? content,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      role: role ?? this.role,
      content: content ?? this.content,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'createdAt': createdAt.toIso8601String(),
      'role': role.name,
      'content': content,
    };
  }

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    return ChatMessage(
      id: map['id'] as int?,
      createdAt: DateTime.parse(map['createdAt'] as String),
      role: ChatRole.values.firstWhere(
        (r) => r.name == map['role'],
        orElse: () => ChatRole.user,
      ),
      content: map['content'] as String,
    );
  }
}
