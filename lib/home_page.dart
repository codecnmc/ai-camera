import 'pose_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'camera_page.dart';
import 'pose_library.dart';
import 'settings_page.dart';
import 'decorative_ui.dart';
import 'creative_studio.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = kIsWeb && Uri.base.queryParameters['tab'] == 'poses' ? 1 : 0;

  bool? _category;
  bool _sorting = false;
  EdgeDraggingAutoScroller? _autoScroll;
  @override
  void dispose() {
    _autoScroll?.stopAutoScroll();
    super.dispose();
  }

  String _search = '';
  bool _searchOpen = false;
  void _camera([PosePreset? pose]) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => CameraPage(initialPose: pose)),
  );
  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData(
      fontFamily: 'PreviewChinese',
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFBA718C)),
      scaffoldBackgroundColor: photoPaper,
      cardTheme: const CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFEAD9DF)),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: photoPaper,
        indicatorColor: Color(0xFFF3D8E3),
      ),
    ),
    // 纸纹铺到波浪底栏背后，透明区域与正文共用同一张背景。
    child: BlossomBackdrop(
      child: PopScope(
        canPop: _selected.isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_deleting && !_sorting) setState(_selected.clear);
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, .025),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_tab),
                    child: switch (_tab) {
                      2 => const CreativeStudio(),
                      3 => const SettingsPage(),
                      _ => _content(),
                    },
                  ),
                ),
              ),
            ),
          ),
          // 底栏独占布局高度，滚动范围和滚动条都止于快门上沿。
          extendBody: false,
          bottomNavigationBar: _selected.isNotEmpty
              ? _batchBar()
              : PhotoBottomTabs(
                  selected: _tab,
                  onCamera: () => _camera(),
                  onSelected: (value) => setState(() {
                    _category = null;
                    _tab = value;
                    _search = '';
                    _searchOpen = false;
                  }),
                ),
        ),
      ),
    ),
  );
  Widget _content() {
    final home = _tab == 0;
    final inset = home ? 20.0 : 12.0;
    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        if (!home) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 26, 16, 12),
            child: Row(
              children: [
                const Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 209,
                      child: DecorativeHeading(
                        title: '姿势灵感',
                        subtitle: '找到适合你的姿态',
                      ),
                    ),
                  ),
                ),
                if (_selected.isEmpty) ...[
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xffc95776),
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: () =>
                        editPose(context, landscape: _category == true),
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: const Text('添加'),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: _searchOpen ? '关闭搜索' : '搜索姿势',
                    onPressed: () => setState(() {
                      _searchOpen = !_searchOpen;
                      _search = '';
                    }),
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xeffff6f2),
                      foregroundColor: const Color(0xff79403a),
                      elevation: 3,
                      shadowColor: const Color(0x5579403a),
                      minimumSize: const Size.square(44),
                    ),
                    icon: Icon(
                      _searchOpen ? Icons.close : Icons.search_rounded,
                    ),
                  ),
                ] else
                  TextButton(
                    onPressed: _deleting || _sorting
                        ? null
                        : () => setState(_selected.clear),
                    child: const Text('取消'),
                  ),
              ],
            ),
          ),
          if (_selected.isEmpty)
            Row(
              children: [
                for (final choice in const [
                  (null, '全部'),
                  (false, '人像'),
                  (true, '风景'),
                ])
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _category = choice.$1),
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              choice.$2,
                              style: TextStyle(
                                color: _category == choice.$1
                                    ? const Color(0xffa44357)
                                    : photoInk,
                                fontSize: 16,
                                fontWeight: _category == choice.$1
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            height: 2,
                            width: _category == choice.$1 ? 48 : 0,
                            color: const Color(0xffbb576b),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            )
          else
            const Center(
              child: Text(
                '拖动标题旁的 ≡ 调整顺序',
                style: TextStyle(color: Color(0xff925661)),
              ),
            ),
          if (_searchOpen && _selected.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
              child: TextField(
                autofocus: true,
                key: const ValueKey('pose-search'),
                onChanged: (value) => setState(() => _search = value),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: '搜索姿势或场景',
                ),
              ),
            ),
        ] else
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 26, inset, 0),
            child: Column(
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '樱咔',
                        style: TextStyle(
                          fontFamily: 'PhotoHeading',
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: Color(0xff722f40),
                          letterSpacing: 3,
                        ),
                      ),
                      Text(
                        '留住每一个自然瞬间',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xff945b62),
                          letterSpacing: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                FrostedSurface(
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(17),
                      child: AspectRatio(
                        aspectRatio: .9,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.asset(
                              photoCover,
                              fit: BoxFit.cover,
                              alignment: const Alignment(.6, 0),
                            ),
                            const IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.bottomLeft,
                                    end: Alignment.topRight,
                                    colors: [
                                      Color(0x99502D36),
                                      Color(0x332D2024),
                                      Colors.transparent,
                                    ],
                                    stops: [0, .45, .8],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 16,
                              top: 16,
                              child: Image.asset(
                                'assets/images/badge-inspiration-pearl.webp',
                                width: 126,
                                height: 46,
                                fit: BoxFit.contain,
                                semanticLabel: '今日灵感',
                              ),
                            ),
                            const Positioned(
                              left: 20,
                              right: 20,
                              bottom: 88,
                              child: Text(
                                '回眸肩视',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'PhotoHeading',
                                  fontSize: 23,
                                  letterSpacing: 2,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  shadows: [Shadow(blurRadius: 6)],
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 16,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: PhotoLaunchButton(
                                  onPressed: () => _camera(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Row(
                  children: [
                    const Expanded(
                      child: DecorativeHeading(
                        title: '姿势灵感',
                        subtitle: '找到适合你的姿态',
                        compact: true,
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _tab = 1),
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: .78),
                        foregroundColor: const Color(0xFF8F3F62),
                        padding: const EdgeInsets.symmetric(horizontal: 15),
                      ),
                      child: const Text('全部 →'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(inset, home ? 16 : 10, inset, 0),
          child: ValueListenableBuilder(
            valueListenable: PosePreset.custom,
            builder: (_, items, child) => _grid(),
          ),
        ),
      ],
    );
  }

  final _selected = <String>{};
  bool _deleting = false;
  void _toggle(PosePreset pose) {
    if (_deleting || _sorting) return;
    setState(() {
      if (!_selected.add(pose.id)) _selected.remove(pose.id);
    });
  }

  Future<void> _deleteSelected() async {
    if (!await confirmPoseDeletion(context, _selected.length) || !mounted) {
      return;
    }
    setState(() => _deleting = true);
    try {
      for (final pose in PosePreset.all.where(
        (p) => _selected.contains(p.id),
      )) {
        await pose.persist(remove: true);
        _selected.remove(pose.id);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('剩余姿势删除失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget _batchBar() {
    final visible = _filtered.map((p) => p.id).toList();
    return Material(
      color: photoPaper,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: _deleting || _sorting
                    ? null
                    : () => setState(() => _selected.addAll(visible)),
                child: const Text('全选'),
              ),
              Text('已选 ${_selected.length} 项'),
              FilledButton.icon(
                onPressed: _deleting || _sorting ? null : _deleteSelected,
                icon: const Icon(Icons.delete_outline),
                label: const Text('删除'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _move(String source, String target) async {
    if (_sorting || _deleting) return;
    setState(() => _sorting = true);
    try {
      await PosePreset.move(_filtered, source, target);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('排序保存失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => _sorting = false);
    }
  }

  Widget _card(BuildContext gridContext, PosePreset pose) {
    final selecting = _selected.isNotEmpty;
    final checked = _selected.contains(pose.id);
    final card = GestureDetector(
      onLongPress: _tab == 1 ? () => _toggle(pose) : null,
      child: PoseCard(
        trailing: _tab != 1
            ? null
            : selecting
            ? Draggable<String>(
                data: pose.id,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                childWhenDragging: const SizedBox.square(
                  dimension: 48,
                  child: Icon(
                    Icons.open_with_rounded,
                    color: Color(0xffbd576f),
                  ),
                ),
                onDragStarted: () {
                  _autoScroll = EdgeDraggingAutoScroller(
                    Scrollable.of(gridContext),
                    velocityScalar: 6,
                  );
                },
                onDragUpdate: (details) =>
                    _autoScroll?.startAutoScrollIfNecessary(
                      Rect.fromCenter(
                        center: details.globalPosition,
                        width: 32,
                        height: 136,
                      ),
                    ),
                onDragEnd: (_) => _autoScroll?.stopAutoScroll(),
                maxSimultaneousDrags: _sorting || _deleting ? 0 : 1,
                feedback: Transform.translate(
                  offset: const Offset(-68, -106),
                  child: Material(
                    elevation: 8,
                    shadowColor: Colors.black38,
                    color: photoPaper,
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 136,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 136,
                            height: 70,
                            child: PosePhoto(pose),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(5),
                            child: Text(
                              pose.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                child: Semantics(
                  label: '拖动排序${pose.title}',
                  child: const SizedBox.square(
                    dimension: 48,
                    child: Icon(
                      Icons.drag_handle_rounded,
                      color: Color(0xffa55359),
                    ),
                  ),
                ),
              )
            : IconButton(
                tooltip: '编辑${pose.title}',
                padding: EdgeInsets.zero,
                icon: const CustomPaint(
                  size: Size.square(24),
                  painter: StudioPen(),
                ),
                onPressed: () => editPose(context, pose: pose),
              ),
        image: Stack(
          fit: StackFit.expand,
          children: [
            PosePhoto(pose),
            if (checked) const ColoredBox(color: Color(0x44a33757)),
            if (selecting)
              Positioned(
                right: 8,
                top: 8,
                child: CircleAvatar(
                  radius: 13,
                  backgroundColor: checked
                      ? const Color(0xffbc5266)
                      : Colors.white70,
                  child: checked
                      ? const Icon(Icons.check, size: 18, color: Colors.white)
                      : null,
                ),
              ),
          ],
        ),
        title: pose.title,
        landscape: pose.landscape,
        detail: pose.sceneTags,
        summary: pose.summary,
        imageRatio: pose.cardRatio,
        onOpen: selecting ? () => _toggle(pose) : () => _camera(pose),
      ),
    );
    if (!selecting) return card;
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != pose.id,
      onAcceptWithDetails: (d) => _move(d.data, pose.id),
      builder: (_, incoming, _) => AnimatedScale(
        duration: const Duration(milliseconds: 140),
        scale: incoming.isEmpty ? 1 : .94,
        child: Stack(
          children: [
            card,
            if (incoming.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        width: 3,
                        color: const Color(0xffbd576f),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<PosePreset> get _filtered => PosePreset.all
      .where(
        (pose) =>
            (_category == null || pose.landscape == _category) &&
            '${pose.title}${pose.detail}${pose.action}${pose.summary}${pose.sceneTags}'
                .contains(_search),
      )
      .toList();

  Widget _grid() {
    final poses = _filtered;
    if (poses.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: Text('暂时没有匹配的姿势')),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 270 ? 1 : 2;
        // 两列独立向下排布，让照片比例和文字高度自然决定卡片高度。
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var column = 0; column < columns; column++) ...[
              if (column > 0) const SizedBox(width: 12),
              Expanded(
                child: Column(
                  children: [
                    for (
                      var index = column;
                      index < poses.length;
                      index += columns
                    )
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _card(context, poses[index]),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
