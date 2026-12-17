import 'package:flutter/material.dart';
import 'camera_panels.dart';
import 'camera_control_api.dart';
import 'pose_library.dart';

class CameraProPanel extends StatelessWidget {
  const CameraProPanel({
    super.key,
    required this.capabilities,
    required this.iso,
    required this.timeNs,
    required this.wb,
    required this.focus,
    required this.busy,
    required this.onRequest,
    required this.parameter,
    required this.ev,
    required this.minEv,
    required this.maxEv,
    required this.onExposure,
  });
  final Map<String, dynamic> capabilities;
  final int? iso, timeNs;
  final int wb;
  final double? focus;
  final bool busy;
  final ValueChanged<CameraControlRequest> onRequest;
  final String parameter;
  final double ev, minEv, maxEv;
  final ValueChanged<double> onExposure;

  Widget _choices(
    String title,
    List<({String label, bool selected, VoidCallback onTap})> items,
  ) => SizedBox(
    height: 48,
    child: Row(
      children: [
        SizedBox(
          width: 46,
          child: Text(
            title,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: item.selected
                            ? photoAccent
                            : Colors.white70,
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        side: item.selected
                            ? const BorderSide(color: photoAccent, width: .7)
                            : BorderSide.none,
                      ),
                      onPressed: busy ? null : item.onTap,
                      child: Text(
                        item.label,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final manual = capabilities['manual'] == true;
    final isoMin = (capabilities['isoMin'] as num?)?.toInt() ?? 0;
    final isoMax = (capabilities['isoMax'] as num?)?.toInt() ?? 0;
    final tMin = (capabilities['timeMin'] as num?)?.toInt() ?? 0;
    final tMax = (capabilities['timeMax'] as num?)?.toInt() ?? 0;
    final modes = (capabilities['wbModes'] as List?)?.cast<int>() ?? <int>[];
    final focusMax = (capabilities['focusMax'] as num?)?.toDouble() ?? 0;
    return CameraPanelSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.tune_rounded, size: 18, color: photoAccent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  {
                        'ISO': '感光度 · ISO',
                        'S': '快门时间',
                        'EV': '曝光补偿',
                        'WB': '白平衡',
                        'AF': '对焦方式',
                      }[parameter] ??
                      '专业控制',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: busy || capabilities.isEmpty
                    ? null
                    : () => onRequest(
                        const CameraControlRequest(
                          autoExposure: true,
                          autoFocus: true,
                          whiteBalance: 1,
                          ev: 0,
                          flash: 'off',
                        ),
                      ),
                child: const Text('全部自动'),
              ),
            ],
          ),
          if (manual && parameter == 'ISO')
            _choices('ISO', [
              (
                label: 'AUTO',
                selected: iso == null,
                onTap: () =>
                    onRequest(const CameraControlRequest(autoExposure: true)),
              ),
              for (final value in [
                50,
                100,
                200,
                400,
                800,
                1600,
                3200,
              ].where((v) => v >= isoMin && v <= isoMax))
                (
                  label: '$value',
                  selected: iso == value,
                  onTap: () => onRequest(CameraControlRequest(iso: value)),
                ),
            ]),
          if (manual && parameter == 'S')
            _choices('快门', [
              (
                label: 'AUTO',
                selected: timeNs == null,
                onTap: () =>
                    onRequest(const CameraControlRequest(autoExposure: true)),
              ),
              for (final value
                  in [4, 8, 15, 30, 60, 125, 250, 500, 1000, 2000, 4000].where(
                    (v) => 1000000000 ~/ v >= tMin && 1000000000 ~/ v <= tMax,
                  ))
                (
                  label: '1/$value',
                  selected: timeNs == 1000000000 ~/ value,
                  onTap: () => onRequest(
                    CameraControlRequest(exposureTimeNs: 1000000000 ~/ value),
                  ),
                ),
            ]),
          if (!manual && (parameter == 'ISO' || parameter == 'S'))
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '当前镜头未提供手动 ISO / 快门能力',
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ),
          if (parameter == 'EV') ...[
            CameraValueSlider(
              label: '曝光 EV',
              value: ev,
              min: minEv,
              max: maxEv,
              valueLabel: '${ev >= 0 ? '+' : ''}${ev.toStringAsFixed(1)}',
              onChanged: busy || iso != null || maxEv <= minEv
                  ? null
                  : onExposure,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: busy
                    ? null
                    : () => iso != null
                          ? onRequest(
                              const CameraControlRequest(
                                autoExposure: true,
                                ev: 0,
                              ),
                            )
                          : onExposure(0),
                child: Text(iso != null ? '恢复自动曝光' : '曝光归零'),
              ),
            ),
          ],
          if (modes.isNotEmpty && parameter == 'WB')
            _choices('WB', [
              for (final entry in {
                1: '自动',
                5: '日光',
                6: '阴天',
                3: '荧光',
                2: '白炽',
              }.entries.where((e) => modes.contains(e.key)))
                (
                  label: entry.value,
                  selected: wb == entry.key,
                  onTap: () =>
                      onRequest(CameraControlRequest(whiteBalance: entry.key)),
                ),
            ]),
          if (focusMax > 0 && parameter == 'AF')
            _choices('对焦', [
              (
                label: 'AF',
                selected: focus == null,
                onTap: () =>
                    onRequest(const CameraControlRequest(autoFocus: true)),
              ),
              for (final entry in {
                0.0: '∞',
                .5: '2 m',
                1.0: '1 m',
                2.0: '0.5 m',
              }.entries.where((e) => e.key <= focusMax))
                (
                  label: entry.value,
                  selected: focus == entry.key,
                  onTap: () =>
                      onRequest(CameraControlRequest(focusDiopters: entry.key)),
                ),
            ]),
          if (parameter == 'AF' && focusMax <= 0)
            const Text(
              '当前镜头仅支持自动对焦',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
          if (parameter == 'WB' && modes.isEmpty)
            const Text(
              '当前平台未提供手动白平衡',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
          if (parameter == 'ISO' || parameter == 'S')
            Text(
              iso == null
                  ? '自动曝光：可调 EV。选择 ISO 或快门后进入手动曝光。'
                  : '手动曝光：ISO $iso · ${timeNs == null ? '' : '${(timeNs! / 1000000).toStringAsFixed(1)} ms'}，EV 补偿暂停。',
              style: const TextStyle(fontSize: 11, color: Colors.white60),
            ),
        ],
      ),
    );
  }
}
