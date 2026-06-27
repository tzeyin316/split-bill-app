class MemberModel {
  final String memberId;
  final String groupId;
  final String? userId;
  final String displayName;
  final String status;

  const MemberModel({
    required this.memberId,
    required this.groupId,
    this.userId,
    required this.displayName,
    this.status = 'active',
  });

  factory MemberModel.fromMap(Map<String, dynamic> map) {
    return MemberModel(
      memberId: map['member_id'] as String,
      groupId: map['group_id'] as String,
      userId: map['user_id'] as String?,
      displayName: map['display_name'] as String? ?? 'Unknown',
      status: map['status'] as String? ?? 'active',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'member_id': memberId,
      'group_id': groupId,
      'user_id': userId,
      'display_name': displayName,
      'status': status,
    };
  }

  bool get isActive => status == 'active';
  bool get isClaimed => userId != null;
}
