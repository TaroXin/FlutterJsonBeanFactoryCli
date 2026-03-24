import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

class FieldInfo {
  FieldInfo({
    required this.name,
    required this.type,
    required this.isNullable,
    required this.isList,
    required this.elemType,
    this.jsonKeyName,
    this.serialize,
    this.deserialize,
    this.isEnum,
  });

  final String name;
  final String type; // maybe with ?
  final bool isNullable;
  final bool isList;
  final String? elemType;
  final String? jsonKeyName;
  final bool? serialize;
  final bool? deserialize;
  final bool? isEnum;
}

class ClassInfo {
  ClassInfo(
      {required this.name,
      required this.fields,
      required this.hasJsonSerializable});
  final String name;
  final List<FieldInfo> fields;
  final bool hasJsonSerializable;
}

class EntitySource {
  EntitySource({
    required this.absolutePath,
    required this.relativePathUnderLib,
    required this.classes,
    required this.imports,
  });

  final String absolutePath;
  final String relativePathUnderLib;
  final List<ClassInfo> classes;
  final List<String>
      imports; // raw import directives (e.g., "import '...';"), from source file
}

class ParsedUnit {
  ParsedUnit(this.classes);
  final List<ClassInfo> classes;
}

ParsedUnit extractClasses(ResolvedUnitResult unit) {
  final classes = <ClassInfo>[];
  for (final decl in unit.unit.declarations) {
    if (decl is ClassDeclaration) {
      bool hasJsonSerializable = false;
      for (final meta in decl.metadata) {
        final id = meta.name;
        final n = id.name;
        if (n == 'JsonSerializable') {
          hasJsonSerializable = true;
          break;
        }
      }
      if (!hasJsonSerializable) continue;

      final classElement = decl.declaredElement;
      final fields = classElement != null
          ? _collectFieldsWithInheritance(classElement)
          : _extractFieldsFromClassAst(decl);

      classes.add(ClassInfo(
        name: decl.name.lexeme,
        fields: fields,
        hasJsonSerializable: hasJsonSerializable,
      ));
    }
  }
  return ParsedUnit(classes);
}

/// 沿 `extends` / mixin 应用链收集实例字段（父类在前，子类在后），供 fromJson / toJson / copyWith 使用。
List<FieldInfo> _collectFieldsWithInheritance(ClassElement classElement) {
  if (classElement.isDartCoreObject) return [];

  final inherited = <FieldInfo>[];
  final supertype = classElement.supertype;
  if (supertype != null) {
    final superElement = supertype.element;
    if (superElement is ClassElement && !superElement.isDartCoreObject) {
      inherited.addAll(_collectFieldsWithInheritance(superElement));
    }
  }

  final own = <FieldInfo>[];
  for (final field in classElement.fields) {
    if (field.isStatic) continue;
    if (field.isSynthetic) continue;
    if (field.isAbstract) continue;
    own.add(_fieldInfoFromFieldElement(field));
  }
  return _dedupeFieldsByNamePreferSubclass([...inherited, ...own]);
}

/// 子类若再次声明与父类同名字段，或分析器在继承链上重复列出，合并后只保留子类一侧的 [FieldInfo]，
/// 避免生成两段 `final T name = ...` 导致变量重复声明。
List<FieldInfo> _dedupeFieldsByNamePreferSubclass(List<FieldInfo> fields) {
  final last = <String, FieldInfo>{};
  for (final f in fields) {
    last[f.name] = f;
  }
  final out = <FieldInfo>[];
  final seen = <String>{};
  for (final f in fields) {
    if (seen.add(f.name)) {
      out.add(last[f.name]!);
    }
  }
  return out;
}

FieldInfo _fieldInfoFromFieldElement(FieldElement field) {
  final dartType = field.type;
  final typeStr = dartType.getDisplayString(withNullability: true);
  final isNullable = dartType.nullabilitySuffix == NullabilitySuffix.question;

  var isList = false;
  String? elem;
  if (dartType is InterfaceType && _isListInterface(dartType)) {
    isList = true;
    if (dartType.typeArguments.isNotEmpty) {
      elem =
          dartType.typeArguments.first.getDisplayString(withNullability: false);
    }
  }

  String? jsonKeyName;
  bool? serialize;
  bool? deserialize;
  bool? isEnum;
  _readJsonFieldFromFieldElement(field, (jk, ser, des, en) {
    jsonKeyName = jk;
    serialize = ser;
    deserialize = des;
    isEnum = en;
  });

  return FieldInfo(
    name: field.name,
    type: typeStr,
    isNullable: isNullable,
    isList: isList,
    elemType: elem,
    jsonKeyName: jsonKeyName,
    serialize: serialize,
    deserialize: deserialize,
    isEnum: isEnum,
  );
}

bool _isListInterface(InterfaceType type) {
  return type.element.name == 'List' && type.element.library.isDartCore;
}

void _readJsonFieldFromFieldElement(
  FieldElement field,
  void Function(
    String? jsonKeyName,
    bool? serialize,
    bool? deserialize,
    bool? isEnum,
  ) out,
) {
  String? jsonKeyName;
  bool? serialize;
  bool? deserialize;
  bool? isEnum;
  for (final ann in field.metadata) {
    if (!_isJsonFieldAnnotation(ann.element)) continue;
    final cv = ann.computeConstantValue();
    if (cv == null || cv.isNull) continue;
    final nameField = cv.getField('name');
    if (nameField != null && !nameField.isNull) {
      final s = nameField.toStringValue();
      if (s != null && s.isNotEmpty) jsonKeyName = s;
    }
    final ser = cv.getField('serialize');
    if (ser != null && !ser.isNull) serialize = ser.toBoolValue();
    final deser = cv.getField('deserialize');
    if (deser != null && !deser.isNull) deserialize = deser.toBoolValue();
    final en = cv.getField('isEnum');
    if (en != null && !en.isNull) isEnum = en.toBoolValue();
  }
  out(jsonKeyName, serialize, deserialize, isEnum);
}

bool _isJsonFieldAnnotation(Element? el) {
  if (el is! ConstructorElement) return false;
  final enclosing = el.enclosingElement;
  return enclosing is ClassElement && enclosing.name == 'JSONField';
}

/// 未解析到 [ClassElement] 时回退：仅当前类声明（与旧版行为一致）。
List<FieldInfo> _extractFieldsFromClassAst(ClassDeclaration decl) {
  final fields = <FieldInfo>[];
  for (final member in decl.members) {
    if (member is FieldDeclaration) {
      final typeNode = member.fields.type;
      final typeStr = typeNode?.toSource() ?? 'dynamic';
      final isList = typeStr.startsWith('List<') || typeStr == 'List';
      final isNullable = typeStr.trim().endsWith('?');
      String? jsonKeyName;
      bool? serialize;
      bool? deserialize;
      bool? isEnum;
      for (final meta in member.metadata) {
        final id = meta.name;
        final name = id.name;
        if (name == 'JSONField') {
          final args = meta.arguments;
          if (args != null) {
            for (final expr in args.arguments) {
              if (expr is NamedExpression) {
                final label = expr.name.label.name;
                if (label == 'name' && expr.expression is StringLiteral) {
                  final s = (expr.expression as StringLiteral).stringValue;
                  if (s != null && s.isNotEmpty) jsonKeyName = s;
                } else if (label == 'serialize' &&
                    expr.expression is BooleanLiteral) {
                  serialize = (expr.expression as BooleanLiteral).value;
                } else if (label == 'deserialize' &&
                    expr.expression is BooleanLiteral) {
                  deserialize = (expr.expression as BooleanLiteral).value;
                } else if (label == 'isEnum' &&
                    expr.expression is BooleanLiteral) {
                  isEnum = (expr.expression as BooleanLiteral).value;
                }
              }
            }
          }
        }
      }
      String? elem;
      if (isList) {
        final src = typeStr.replaceAll(' ', '');
        final start = src.indexOf('<');
        final end = src.lastIndexOf('>');
        if (start >= 0 && end > start) {
          elem = src.substring(start + 1, end).replaceAll('?', '');
        }
      }
      for (final v in member.fields.variables) {
        final name = v.name.lexeme;
        fields.add(FieldInfo(
          name: name,
          type: typeStr,
          isNullable: isNullable,
          isList: isList,
          elemType: elem,
          jsonKeyName: jsonKeyName,
          serialize: serialize,
          deserialize: deserialize,
          isEnum: isEnum,
        ));
      }
    }
  }
  return fields;
}
