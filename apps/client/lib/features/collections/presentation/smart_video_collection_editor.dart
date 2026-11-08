import 'package:flutter/material.dart';

import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_menu_control.dart';
import '../application/smart_video_collection_providers.dart';

typedef SmartVideoCollectionEdit = ({
  String name,
  SmartVideoCollectionMediaScope mediaScope,
  SmartVideoCollectionStateFilter stateFilter,
  SmartVideoCollectionRecency recency,
  SmartVideoCollectionRules rules,
  bool showOnHome,
});

Future<SmartVideoCollectionEdit?> showSmartVideoCollectionEditor(
  BuildContext context, {
  SmartVideoCollection? collection,
}) => showDialog<SmartVideoCollectionEdit>(
  context: context,
  builder: (_) => _SmartVideoCollectionEditor(collection: collection),
);

class _SmartVideoCollectionEditor extends StatefulWidget {
  const _SmartVideoCollectionEditor({this.collection});
  final SmartVideoCollection? collection;

  @override
  State<_SmartVideoCollectionEditor> createState() =>
      _SmartVideoCollectionEditorState();
}

class _SmartVideoCollectionEditorState
    extends State<_SmartVideoCollectionEditor> {
  late final TextEditingController _name, _genre;
  late SmartVideoCollectionMediaScope _mediaScope;
  late SmartVideoCollectionStateFilter _stateFilter;
  late SmartVideoCollectionRecency _recency;
  late SmartVideoCollectionRuleMatchMode _matchMode;
  late SmartVideoCollectionYearRule _year;
  late SmartVideoCollectionProviderRatingRule _providerRating;
  late SmartVideoCollectionUserRatingRule _userRating;
  late SmartVideoCollectionSourceRule _source;
  late bool _showOnHome;

  bool get _editing => widget.collection != null;

  @override
  void initState() {
    super.initState();
    final collection = widget.collection;
    final rules = collection?.rules ?? const SmartVideoCollectionRules();
    _name = TextEditingController(text: collection?.name ?? '新建智能集合');
    _genre = TextEditingController(text: rules.genreKeyword);
    _mediaScope = collection?.mediaScope ?? SmartVideoCollectionMediaScope.all;
    _stateFilter =
        collection?.stateFilter ?? SmartVideoCollectionStateFilter.any;
    _recency = collection?.recency ?? SmartVideoCollectionRecency.anytime;
    _matchMode = rules.matchMode;
    _year = rules.year;
    _providerRating = rules.providerRating;
    _userRating = rules.userRating;
    _source = rules.source;
    _showOnHome = collection?.showOnHome ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _genre.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop((
      name: name,
      mediaScope: _mediaScope,
      stateFilter: _stateFilter,
      recency: _recency,
      rules: SmartVideoCollectionRules(
        matchMode: _matchMode,
        year: _year,
        providerRating: _providerRating,
        userRating: _userRating,
        genreKeyword: _genre.text.trim(),
        source: _source,
      ),
      showOnHome: _showOnHome,
    ));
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
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _SmartCollectionIcon(size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _editing ? '编辑智能集合' : '新建智能集合',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '保存筛选规则，内容随媒体库自动更新。',
                          style: TextStyle(
                            color: palette.secondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      _section(
                        palette,
                        title: '基础设置',
                        subtitle: '定义集合名称、媒体范围和基础状态。',
                        icon: Icons.tune_rounded,
                        children: [
                          _row(
                            '名称',
                            Icons.edit_outlined,
                            TextField(
                              key: const ValueKey('smart-collection-name'),
                              controller: _name,
                              autofocus: true,
                              textAlign: TextAlign.center,
                              onChanged: (_) => setState(() {}),
                              onSubmitted: (_) => _save(),
                              decoration: const InputDecoration(
                                hintText: '智能集合',
                                isDense: true,
                              ),
                            ),
                          ),
                          _enumRow(
                            '媒体类型',
                            Icons.video_library_outlined,
                            _mediaScope,
                            SmartVideoCollectionMediaScope.values,
                            (value) => setState(() => _mediaScope = value),
                          ),
                          _enumRow(
                            '状态条件',
                            Icons.filter_list_rounded,
                            _stateFilter,
                            SmartVideoCollectionStateFilter.values,
                            (value) => setState(() => _stateFilter = value),
                          ),
                          _enumRow(
                            '加入时间',
                            Icons.calendar_month_outlined,
                            _recency,
                            SmartVideoCollectionRecency.values,
                            (value) => setState(() => _recency = value),
                          ),
                          _row(
                            '首页展示',
                            Icons.home_outlined,
                            Align(
                              alignment: Alignment.centerRight,
                              child: Switch.adaptive(
                                key: const ValueKey(
                                  'smart-collection-show-on-home',
                                ),
                                value: _showOnHome,
                                onChanged: (value) =>
                                    setState(() => _showOnHome = value),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _section(
                        palette,
                        title: '匹配规则',
                        subtitle: '多个规则按条件关系组合，结果会随媒体库自动更新。',
                        icon: Icons.checklist_rounded,
                        children: [
                          _enumRow(
                            '条件关系',
                            Icons.checklist_rounded,
                            _matchMode,
                            SmartVideoCollectionRuleMatchMode.values,
                            (value) => setState(() => _matchMode = value),
                          ),
                          _enumRow(
                            '年份',
                            Icons.calendar_today_outlined,
                            _year,
                            SmartVideoCollectionYearRule.values,
                            (value) => setState(() => _year = value),
                          ),
                          _enumRow(
                            '资料评分',
                            Icons.bar_chart_rounded,
                            _providerRating,
                            SmartVideoCollectionProviderRatingRule.values,
                            (value) => setState(() => _providerRating = value),
                          ),
                          _enumRow(
                            '我的评级',
                            Icons.star_outline_rounded,
                            _userRating,
                            SmartVideoCollectionUserRatingRule.values,
                            (value) => setState(() => _userRating = value),
                          ),
                          _row(
                            '题材',
                            Icons.sell_outlined,
                            TextField(
                              key: const ValueKey(
                                'smart-collection-genre-keyword',
                              ),
                              controller: _genre,
                              textAlign: TextAlign.center,
                              decoration: const InputDecoration(
                                hintText: '动作 / 科幻',
                                isDense: true,
                              ),
                            ),
                          ),
                          _enumRow(
                            '来源',
                            Icons.all_inbox_outlined,
                            _source,
                            SmartVideoCollectionSourceRule.values,
                            (value) => setState(() => _source = value),
                          ),
                        ],
                      ),
                      const SizedBox(height: 92),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: palette.border),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const ValueKey('smart-collection-save'),
                    onPressed: _name.text.trim().isEmpty ? null : _save,
                    icon: const Icon(Icons.check_rounded, size: 16),
                    label: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(
    SourceSheetPalette palette, {
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Widget> children,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.control.withValues(alpha: .66),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: palette.border),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: palette.secondary),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(color: palette.secondary, fontSize: 12),
          ),
          const SizedBox(height: 12),
          for (final child in children) child,
        ],
      ),
    ),
  );

  Widget _row(String title, IconData icon, Widget control) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final label = Row(
          children: [
            Icon(icon, size: 17),
            const SizedBox(width: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        );
        if (constraints.maxWidth < 440 ||
            MediaQuery.textScalerOf(context).scale(13) > 19) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label,
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: control),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: label),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 120, maxWidth: 300),
              child: control,
            ),
          ],
        );
      },
    ),
  );

  Widget _enumRow<T extends Object>(
    String title,
    IconData icon,
    T value,
    List<T> values,
    ValueChanged<T> onSelected,
  ) => _row(
    title,
    icon,
    AppMenuControl<T>(
      value: value,
      label: _label(value),
      values: values,
      itemLabel: _label,
      onSelected: onSelected,
      minWidth: 120,
      maxWidth: 176,
    ),
  );

  String _label(Object value) => switch (value) {
    SmartVideoCollectionMediaScope value => value.label,
    SmartVideoCollectionStateFilter value => value.label,
    SmartVideoCollectionRecency value => value.label,
    SmartVideoCollectionRuleMatchMode value => value.label,
    SmartVideoCollectionYearRule value => value.label,
    SmartVideoCollectionProviderRatingRule value => value.label,
    SmartVideoCollectionUserRatingRule value => value.label,
    SmartVideoCollectionSourceRule value => value.label,
    _ => value.toString(),
  };
}

class _SmartCollectionIcon extends StatelessWidget {
  const _SmartCollectionIcon({this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: Icon(Icons.view_carousel_outlined, size: size * .82),
        ),
        Positioned(
          right: -1,
          top: -2,
          child: Icon(Icons.auto_awesome_rounded, size: size * .38),
        ),
      ],
    ),
  );
}

class SmartVideoCollectionIcon extends StatelessWidget {
  const SmartVideoCollectionIcon({this.size = 22, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => _SmartCollectionIcon(size: size);
}
