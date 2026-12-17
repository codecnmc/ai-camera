import 'lut_picker.dart';
import 'photo_input.dart';
import 'package:flutter/material.dart';
import 'decorative_ui.dart';
import 'photo_editor_page.dart';
import 'ai_creation_page.dart';
import 'pose_library.dart';

class CreativeStudio extends StatelessWidget {
  const CreativeStudio({super.key});

  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 24, 18, 26),
    children: [
      const DecorativeHeading(title: '创作工作室', subtitle: '让灵感慢慢成为画面'),
      const SizedBox(height: 18),
      _entry(context, ai: false),
      const SizedBox(height: 12),
      _entry(context, ai: true),
      const SizedBox(height: 12),
      StudioSurface(
        colors: const [Color(0xfffffcf9), Color(0xfff6dfdf)],
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 1,
          ),
          leading: const LutIcon(size: 52),
          title: const Text(
            'LUT 色彩库',
            style: TextStyle(
              fontFamily: 'PhotoHeading',
              fontWeight: FontWeight.bold,
              color: photoRose,
              fontSize: 20,
            ),
          ),
          subtitle: const Text('预览色调 · 管理我的 LUT'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _open(context, const LutLibraryPage()),
        ),
      ),
      const SizedBox(height: 14),
      const StudioSection('用样片练习'),
      const SizedBox(height: 14),
      Row(
        children: [
          for (final sample in [
            ('暖调街景', photoCover),
            ('春日漫步', 'assets/images/reference-v2/pose-walking.jpg'),
            ('窗边人像', 'assets/images/reference-v2/pose-seated.jpg'),
          ]) ...[
            if (sample.$2 != photoCover) const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _open(context, PhotoEditorPage(photo: sample.$2)),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: .86,
                        child: Image.asset(
                          sample.$2,
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      sample.$1,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xff774d47),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    ],
  );

  Widget _entry(BuildContext context, {required bool ai}) {
    final accent = ai ? const Color(0xff79557d) : const Color(0xff984c50);
    return StudioSurface(
      colors: ai
          ? const [Color(0xfffffbfe), Color(0xffece4f6)]
          : const [Color(0xfffffcf7), Color(0xffffded3)],
      child: InkWell(
        onTap: () async {
          if (ai) return _open(context, const AiCreationPage());
          final picked = await pickPhoto(context);
          if (context.mounted && picked != null) {
            _open(context, PhotoEditorPage(picked: picked));
          }
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 6, 12),
          child: Row(
            children: [
              Expanded(
                flex: 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ai ? 'AI 创作' : '图片编辑',
                      style: TextStyle(
                        fontFamily: 'PhotoHeading',
                        fontWeight: FontWeight.bold,
                        fontSize: 23,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      ai ? '用对话生成或修改图片' : '裁剪、旋转、调色与滤镜',
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.6,
                        color: Color(0xff795b60),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          ai ? '开始对话' : '开始编辑',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 17,
                          color: accent,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 10,
                child: AspectRatio(
                  aspectRatio: 1.32,
                  child: StudioArt(ai ? 'dream' : 'prints'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
