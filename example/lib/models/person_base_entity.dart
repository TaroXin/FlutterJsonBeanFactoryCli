import 'dart:convert';

import 'package:example/generated/json/base/json_field.dart';
import 'package:example/generated/json/person_base_entity.g.dart';

/// 人员状态（父类文件内枚举，子类序列化时一并参与）
enum PersonStatus {
  active,
  archived,
  suspended,
}

/// 父类实体 —— 单独文件，作为多层级继承的根。
///
/// 包含基础标识、联系信息、枚举、列表与时间等，供子类扩展业务字段。
@JsonSerializable()
class PersonBaseEntity {
  /// 业务主键
  late int id = 0;

  /// 展示名
  String? displayName;

  /// 邮箱
  String? email;

  /// 账号状态
  @JSONField(isEnum: true)
  PersonStatus? status;

  /// 标签
  List<String>? tags;

  /// 创建时间（ISO8601 与 jsonConvert 一致）
  DateTime? createdAt;

  PersonBaseEntity();

  factory PersonBaseEntity.fromJson(Map<String, dynamic> json) =>
      $PersonBaseEntityFromJson(json);

  Map<String, dynamic> toJson() => $PersonBaseEntityToJson(this);

  @override
  String toString() => jsonEncode(this);
}
