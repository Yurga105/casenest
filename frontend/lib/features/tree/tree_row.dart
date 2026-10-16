import 'package:flutter/material.dart';

import '../../core/design_tokens.dart';

/// Строка дерева (спецификация v2): высота 30, деликатная hover-подсветка
/// (120 мс), быстрая кнопка «+» при наведении, у папок — шеврон с плавным
/// поворотом (160 мс). Semantics: собственная метка строки = имя узла —
/// по ней кликают e2e-тесты (aria-label строк дерева).
///
/// Кнопка «+» скрыта визуально, пока нет наведения, но остаётся в
/// semantics-дереве (клавиатура/скринридер); на тач-устройствах её роль
/// закрывают постоянные кнопки «Модуль»/«Подмодуль» и контекстное меню.
class TreeRow extends StatefulWidget {
  const TreeRow({
    super.key,
    required this.label,
    required this.onTap,
    this.leading,
    this.chevron = false,
    this.expanded = false,
    this.onQuickAdd,
    this.quickAddTooltip,
    this.trailing,
    this.selected = false,
    this.indent = 0,
    this.emphasized = false,
  });

  final String label;
  final VoidCallback onTap;

  /// Иконка-префикс (файл/папка у модулей).
  final Widget? leading;

  /// Шеврон-раскрывашка (узлы-папки, например проекты).
  final bool chevron;
  final bool expanded;

  /// Быстрое добавление потомка; null — кнопки «+» нет.
  final VoidCallback? onQuickAdd;
  final String? quickAddTooltip;

  /// Хвост строки (контекстное меню); виден всегда.
  final Widget? trailing;

  final bool selected;

  /// Отступ уровня вложенности, px.
  final double indent;

  /// Проекты — 500, модули — обычные 400.
  final bool emphasized;

  @override
  State<TreeRow> createState() => _TreeRowState();
}

class _TreeRowState extends State<TreeRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: AppTokens.durFast,
        curve: AppTokens.curve,
        height: AppTokens.rowH,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTokens.radius),
          color: widget.selected
              ? palette.accentBg
              : _hovered
                  ? palette.hoverBg
                  : const Color(0x00000000),
          border: Border(
            // Полоска выбранного узла; постоянная ширина — без прыжка вёрстки.
            left: BorderSide(
              width: 2,
              color: widget.selected ? palette.accent : const Color(0x00000000),
            ),
          ),
        ),
        child: InkWell(
          onTap: widget.onTap,
          child: Semantics(
            label: widget.label,
            button: true,
            selected: widget.selected,
            child: Row(
              children: [
                SizedBox(width: widget.indent + AppTokens.sp1),
                if (widget.chevron)
                  AnimatedRotation(
                    turns: widget.expanded ? 0.25 : 0,
                    duration: AppTokens.durBase,
                    curve: AppTokens.curve,
                    child: Icon(Icons.chevron_right,
                        size: AppTokens.iconSm, color: palette.onSurfaceMuted),
                  )
                else if (widget.leading != null)
                  IconTheme.merge(
                    data: IconThemeData(
                        size: AppTokens.iconSm, color: palette.onSurfaceMuted),
                    child: widget.leading!,
                  )
                else
                  const SizedBox(width: 6),
                const SizedBox(width: AppTokens.sp1),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight:
                              widget.emphasized ? FontWeight.w500 : null,
                        ),
                  ),
                ),
                if (widget.trailing != null)
                  Padding(
                    padding: const EdgeInsets.only(right: AppTokens.sp1),
                    child: widget.trailing,
                  ),
                if (widget.onQuickAdd != null)
                  Padding(
                    padding: const EdgeInsets.only(right: AppTokens.sp1),
                    child: _FadeIn(
                      visible: _hovered,
                      child: IconButton(
                        tooltip: widget.quickAddTooltip,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                            width: 22, height: 22),
                        iconSize: 14,
                        color: palette.onSurfaceMuted,
                        icon: const Icon(Icons.add),
                        onPressed: widget.onQuickAdd,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Плавное появление hover-контролов: в semantics остаётся всегда,
/// указатель игнорируется, пока невидим.
class _FadeIn extends StatelessWidget {
  const _FadeIn({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: AppTokens.durFast,
        curve: AppTokens.curve,
        child: IgnorePointer(ignoring: !visible, child: child),
      );
}