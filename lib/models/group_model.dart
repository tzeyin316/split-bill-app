class GroupModel {
  final String groupId;
  final String groupName;
  final String groupCode;
  final String baseCurrency;
  final String? createdBy;
  final String createdAt;

  const GroupModel({
    required this.groupId,
    required this.groupName,
    required this.groupCode,
    required this.baseCurrency,
    this.createdBy,
    required this.createdAt,
  });

  factory GroupModel.fromMap(Map<String, dynamic> map) {
    return GroupModel(
      groupId: map['group_id'] as String,
      groupName: map['group_name'] as String,
      groupCode: map['group_code'] as String,
      baseCurrency: map['base_currency'] as String,
      createdBy: map['created_by'] as String?,
      createdAt: map['created_at'] as String,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'group_id': groupId,
      'group_name': groupName,
      'group_code': groupCode,
      'base_currency': baseCurrency,
      'created_by': createdBy,
      'created_at': createdAt,
    };
  }
}
