import 'dart:convert';

import 'package:example/generated/json/base/json_field.dart';
import 'package:example/generated/json/employee_profile_entity.g.dart';
import 'package:example/models/address_entity.dart';
import 'package:example/models/person_base_entity.dart';

/// 员工档案 —— 继承 [PersonBaseEntity]，父类在独立文件中。
///
/// 演示：跨文件继承、嵌套 [AddressEntity]、与父类字段合并序列化。
@JsonSerializable()
class EmployeeProfileEntity extends PersonBaseEntity {
  /// 部门
  String? department;

  /// 绩效系数
  late double performanceScore = 1.0;

  /// 办公地址（嵌套实体）
  AddressEntity? office;

  /// 技能列表
  List<String>? skills;

  /// 是否远程
  late bool remotePreferred = false;

  EmployeeProfileEntity();

  factory EmployeeProfileEntity.fromJson(Map<String, dynamic> json) =>
      $EmployeeProfileEntityFromJson(json);

  @override
  Map<String, dynamic> toJson() => $EmployeeProfileEntityToJson(this);

  @override
  String toString() => jsonEncode(this);
}
