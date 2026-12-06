import 'package:flutter_test/flutter_test.dart';

/// 模拟新的范围选择逻辑：
/// - 勾选只增删单个，不自动扩展
/// - 点「范围选择」按钮时，取选中顺序里最后两项，把之间全部加进来
class RangeSelector {
  final List<String> visible;
  RangeSelector(this.visible);

  final Set<String> selected = {};
  final List<String> order = [];

  void toggle(String id) {
    if (selected.contains(id)) {
      selected.remove(id);
      order.remove(id);
    } else {
      selected.add(id);
      order.add(id);
    }
  }

  /// 返回被选中的区间长度，无法选区返回 null
  String? applyRange() {
    if (order.length < 2) return null;
    final last = order[order.length - 1];
    final prev = order[order.length - 2];
    final i1 = visible.indexOf(prev);
    final i2 = visible.indexOf(last);
    if (i1 < 0 || i2 < 0) return null;
    final a = i1 < i2 ? i1 : i2;
    final b = i1 < i2 ? i2 : i1;
    for (var i = a; i <= b; i++) {
      selected.add(visible[i]);
    }
    return '$a-$b';
  }
}

void main() {
  const visible = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];

  test('只勾选两项时不自动扩展，必须调用 applyRange', () {
    final r = RangeSelector(visible);
    r.toggle('b');
    r.toggle('e');
    expect(r.selected, {'b', 'e'}); // 未点按钮 → 只有两项
  });

  test('点范围选择 → 选中首尾之间全部', () {
    final r = RangeSelector(visible);
    r.toggle('b');
    r.toggle('e');
    final range = r.applyRange();
    expect(range, '1-4');
    expect(r.selected, {'b', 'c', 'd', 'e'});
  });

  test('反向选择同样成立', () {
    final r = RangeSelector(visible);
    r.toggle('e');
    r.toggle('b');
    r.applyRange();
    expect(r.selected, {'b', 'c', 'd', 'e'});
  });

  test('取的是最后两项，前面选的项不参与计算范围', () {
    final r = RangeSelector(visible);
    r.toggle('a'); // 干扰项
    r.toggle('c');
    r.toggle('f');
    r.applyRange();
    // 区间应为 c..f，a 单独保留
    expect(r.selected.containsAll({'c', 'd', 'e', 'f'}), isTrue);
    expect(r.selected.contains('a'), isTrue);
    expect(r.selected.contains('b'), isFalse);
  });

  test('只选一项时按钮无效', () {
    final r = RangeSelector(visible);
    r.toggle('c');
    expect(r.applyRange(), isNull);
    expect(r.selected, {'c'});
  });

  test('取消选中会从顺序里移除', () {
    final r = RangeSelector(visible);
    r.toggle('b');
    r.toggle('e');
    r.toggle('e'); // 取消
    expect(r.order, ['b']);
    expect(r.applyRange(), isNull);
  });
}
