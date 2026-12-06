import 'dart:math' as math;

import 'package:flutter/material.dart';

const int kBold = 1;
const int kItalic = 2;
const int kUnder = 4;
const int kStrike = 8;

/// Formatação de um caractere: negrito/itálico/sublinhado/tachado,
/// tamanho (0 = padrão), cor do texto (0 = padrão) e cor de destaque (0 = nenhuma).
@immutable
class Fmt {
  final int flags;
  final int size;
  final int color;
  final int bg;

  const Fmt({this.flags = 0, this.size = 0, this.color = 0, this.bg = 0});

  static const Fmt none = Fmt();

  bool has(int f) => flags & f != 0;
  bool get isNone => flags == 0 && size == 0 && color == 0 && bg == 0;

  Fmt copyWith({int? flags, int? size, int? color, int? bg}) => Fmt(
        flags: flags ?? this.flags,
        size: size ?? this.size,
        color: color ?? this.color,
        bg: bg ?? this.bg,
      );

  Fmt toggled(int f, bool on) => copyWith(flags: on ? (flags | f) : (flags & ~f));

  TextStyle toStyle(TextStyle base) {
    final decos = <TextDecoration>[];
    final bd = base.decoration;
    if (bd != null && bd != TextDecoration.none) decos.add(bd);
    if (has(kUnder)) decos.add(TextDecoration.underline);
    if (has(kStrike)) decos.add(TextDecoration.lineThrough);
    return TextStyle(
      fontWeight: has(kBold) ? FontWeight.w700 : null,
      fontStyle: has(kItalic) ? FontStyle.italic : null,
      fontSize: size > 0 ? size.toDouble() : null,
      color: color != 0 ? Color(color) : null,
      backgroundColor: bg != 0 ? Color(bg) : null,
      decoration: decos.isEmpty ? null : TextDecoration.combine(decos),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Fmt &&
      other.flags == flags &&
      other.size == size &&
      other.color == color &&
      other.bg == bg;

  @override
  int get hashCode => Object.hash(flags, size, color, bg);
}

/// Controlador de texto que guarda a formatação de cada caractere e a
/// mantém alinhada enquanto o texto é editado.
class RichController extends TextEditingController {
  List<Fmt> fmts;

  /// Formato escolhido com o cursor parado (vale para o que for digitado a seguir).
  Fmt? typing;

  RichController({String text = '', List<dynamic>? rich})
      : fmts = _decode(rich, text.length),
        super(text: text);

  static List<Fmt> _decode(List<dynamic>? rich, int n) {
    final out = <Fmt>[];
    if (rich != null) {
      for (final r in rich) {
        if (r is List && r.length >= 5) {
          final len = (r[0] as num).toInt().clamp(0, n);
          final f = Fmt(
            flags: (r[1] as num).toInt(),
            size: (r[2] as num).toInt(),
            color: (r[3] as num).toInt(),
            bg: (r[4] as num).toInt(),
          );
          for (var i = 0; i < len && out.length < n; i++) {
            out.add(f);
          }
        }
      }
    }
    while (out.length < n) {
      out.add(Fmt.none);
    }
    return out;
  }

  /// Formatação em blocos [tamanho, flags, size, cor, destaque]; null se não há nenhuma.
  List<List<int>>? encode([int start = 0, int? end]) {
    final e = math.min(end ?? fmts.length, fmts.length);
    final s = math.max(0, math.min(start, e));
    final runs = <List<int>>[];
    var any = false;
    var i = s;
    while (i < e) {
      var j = i + 1;
      while (j < e && fmts[j] == fmts[i]) {
        j++;
      }
      final f = fmts[i];
      if (!f.isNone) any = true;
      runs.add([j - i, f.flags, f.size, f.color, f.bg]);
      i = j;
    }
    return any ? runs : null;
  }

  // ------------------------------------------------------------- edição

  @override
  TextEditingValue get value => super.value;

  @override
  set value(TextEditingValue v) {
    final old = text;
    if (v.text != old) {
      _adjust(old, v.text);
    } else if (v.selection != super.value.selection) {
      typing = null;
    }
    super.value = v;
  }

  void _adjust(String old, String nw) {
    if (fmts.length > old.length) {
      fmts = fmts.sublist(0, old.length);
    }
    while (fmts.length < old.length) {
      fmts.add(Fmt.none);
    }
    final maxP = math.min(old.length, nw.length);
    var p = 0;
    while (p < maxP && old.codeUnitAt(p) == nw.codeUnitAt(p)) {
      p++;
    }
    var s = 0;
    while (s < maxP - p &&
        old.codeUnitAt(old.length - 1 - s) == nw.codeUnitAt(nw.length - 1 - s)) {
      s++;
    }
    final ins = typing ?? (p > 0 ? fmts[p - 1] : (fmts.isNotEmpty ? fmts[0] : Fmt.none));
    final added = nw.length - p - s;
    fmts = [
      ...fmts.sublist(0, p),
      for (var i = 0; i < added; i++) ins,
      ...fmts.sublist(old.length - s),
    ];
  }

  // --------------------------------------------------------- formatação

  /// Formato no cursor (ou no começo da seleção).
  Fmt current() {
    final s = selection;
    if (!s.isValid) return Fmt.none;
    if (s.isCollapsed) {
      if (typing != null) return typing!;
      final i = s.start;
      if (i > 0 && i <= fmts.length) return fmts[i - 1];
      return fmts.isNotEmpty ? fmts[0] : Fmt.none;
    }
    final i = math.min(s.start, fmts.length - 1);
    return i >= 0 ? fmts[i] : Fmt.none;
  }

  /// Liga/desliga negrito, itálico etc. Retorna true se mudou texto existente.
  bool toggleFlag(int flag) {
    final s = selection;
    if (!s.isValid) return false;
    if (s.isCollapsed) {
      final c = current();
      typing = c.toggled(flag, !c.has(flag));
      notifyListeners();
      return false;
    }
    final a = math.min(s.start, fmts.length);
    final b = math.min(s.end, fmts.length);
    var all = b > a;
    for (var i = a; i < b; i++) {
      if (!fmts[i].has(flag)) {
        all = false;
        break;
      }
    }
    for (var i = a; i < b; i++) {
      fmts[i] = fmts[i].toggled(flag, !all);
    }
    notifyListeners();
    return b > a;
  }

  /// Aplica tamanho/cor/destaque. Retorna true se mudou texto existente.
  bool applyFmt(Fmt Function(Fmt) fn) {
    final s = selection;
    if (!s.isValid) return false;
    if (s.isCollapsed) {
      typing = fn(current());
      notifyListeners();
      return false;
    }
    final a = math.min(s.start, fmts.length);
    final b = math.min(s.end, fmts.length);
    for (var i = a; i < b; i++) {
      fmts[i] = fn(fmts[i]);
    }
    notifyListeners();
    return b > a;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final t = text;
    if (fmts.length != t.length || fmts.every((f) => f.isNone)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final base = style ?? const TextStyle();
    final kids = <InlineSpan>[];
    var i = 0;
    while (i < t.length) {
      var j = i + 1;
      while (j < t.length && fmts[j] == fmts[i]) {
        j++;
      }
      kids.add(TextSpan(
        text: t.substring(i, j),
        style: fmts[i].isNone ? null : fmts[i].toStyle(base),
      ));
      i = j;
    }
    return TextSpan(style: style, children: kids);
  }
}
