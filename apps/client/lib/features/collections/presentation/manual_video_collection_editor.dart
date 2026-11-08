import 'package:flutter/material.dart';

import '../../../ui/theme/source_sheet_palette.dart';

typedef ManualVideoCollectionEdit = ({String name, bool showOnHome});

Future<ManualVideoCollectionEdit?> showManualVideoCollectionEditor(
  BuildContext context, {
  String name = '新集合',
  bool showOnHome = false,
  bool renaming = false,
}) => showDialog<ManualVideoCollectionEdit>(
  context: context,
  builder: (_) => _ManualVideoCollectionEditor(
    initialName: name,
    initialShowOnHome: showOnHome,
    renaming: renaming,
  ),
);

class _ManualVideoCollectionEditor extends StatefulWidget {
  const _ManualVideoCollectionEditor({
    required this.initialName,
    required this.initialShowOnHome,
    required this.renaming,
  });

  final String initialName;
  final bool initialShowOnHome, renaming;

  @override
  State<_ManualVideoCollectionEditor> createState() =>
      _ManualVideoCollectionEditorState();
}

class _ManualVideoCollectionEditorState
    extends State<_ManualVideoCollectionEditor> {
  late final TextEditingController _name;
  late bool _showOnHome;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.initialName.length,
      );
    _showOnHome = widget.initialShowOnHome;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop((name: name, showOnHome: _showOnHome));
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: palette.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.renaming ? '重命名集合' : '新建集合',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '手动整理想放在一起看的电影、剧集或单集。',
                style: TextStyle(color: palette.secondary, fontSize: 13),
              ),
              const SizedBox(height: 22),
              Text(
                '集合设置',
                style: TextStyle(
                  color: palette.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '名称与首页展示只影响 ReelNest 内部整理方式。',
                style: TextStyle(color: palette.secondary, fontSize: 12),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('manual-collection-name'),
                controller: _name,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(
                  labelText: '名称',
                  hintText: '新集合',
                  prefixIcon: Icon(Icons.inventory_2_outlined, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                key: const ValueKey('manual-collection-show-on-home'),
                contentPadding: EdgeInsets.zero,
                title: const Text('在首页展示'),
                subtitle: const Text('仅在集合中有内容时显示，首页最多展示 12 项。'),
                value: _showOnHome,
                onChanged: (value) => setState(() => _showOnHome = value),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('manual-collection-save'),
                    onPressed: _name.text.trim().isEmpty ? null : _save,
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
