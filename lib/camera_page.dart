import 'lut_picker.dart';
import 'photo_input.dart';
import 'pose_manager.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'camera_panels.dart';
import 'camera_focus_feedback.dart';
import 'beauty_preview.dart';
import 'beauty_frames.dart';
import 'photo_beauty.dart';
import 'professional_camera.dart';
import 'camera_control_api.dart';
import 'camera_assistant.dart';
import 'camera_pro_panel.dart';
import 'camera_mode_controls.dart';
import 'camera_shutter_button.dart';
import 'camera_zoom_control.dart';
import 'camera_exposure_rail.dart';
import 'system_asr.dart';
import 'system_tts.dart';
import 'voice_camera_command.dart';
import 'voice_settings_page.dart';
import 'face_framing.dart';
import 'framing_guide.dart';
import 'photo_filter.dart';
import 'pose_library.dart';
import 'scene_coach.dart';
import 'settings_page.dart';

const _accent = photoAccent;
const _surface = Color(0xFF171719);
const _gallery = MethodChannel('app.smartphoto/gallery');

enum _CameraPanel { filters, beauty, more, voice, professional }

class CameraPage extends StatefulWidget {
  const CameraPage({super.key, this.initialPose, this.controls});

  final PosePreset? initialPose;
  final CameraControlApi? controls;

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  final _faceFraming = FaceFraming();
  final _clock = Stopwatch()..start();
  Future<void> _operations = Future.value();
  Future<void>? _analysis;
  Timer? _guideWatchdog;
  int _guideSession = 0;
  int _frameErrors = 0;
  List<CameraDescription>? _cameras;
  CameraController? _camera;
  CameraLensDirection _direction = CameraLensDirection.back;
  Size _viewport = Size.zero;
  XFile? _capture;
  XFile? _thumbnail;
  Uint8List? _galleryPreview;
  int _previewRequest = 0;

  Future<void> _refreshGallery({bool requestAccess = false}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final request = ++_previewRequest;
    try {
      final bytes = await _gallery.invokeMethod<Uint8List>(
        requestAccess ? 'allowPreview' : 'latest',
      );
      if (mounted && request == _previewRequest) {
        setState(() => _galleryPreview = bytes);
      }
    } on PlatformException {
      if (mounted && requestAccess) _show('相册预览暂不可用');
    } on MissingPluginException {
      return;
    }
  }

  late PosePreset? _pose = widget.initialPose;
  bool _readingScene = false;
  bool _sceneDismissed = false;
  Completer<CameraImage>? _sceneFrame;
  LutChoice? _lut;
  PhotoFilter _filter = PhotoFilter.original;
  PhotoAspect _aspect = PhotoAspect.standard;
  _CameraPanel? _panel;
  bool _grid = true;
  final _strength = ValueNotifier<double>(65);
  double get _filterStrength => _strength.value;
  final _filterSample = BeautyFrames(thumbnail: true);
  bool _originalPreview = false;
  bool _browsingLuts = false;
  bool _mirrorSelfie = true;
  int _focusRequest = 0;
  bool _changingFocusLock = false;
  final _zoomDisplay = ValueNotifier<double>(1);
  int _lastFilterSample = -100;
  final Map<String, double> _beauty = {};
  final _beautyFrames = BeautyFrames();
  bool _reviewBeauty = false;
  int _delay = 0;
  int _countdown = 0;
  double _ev = 0;
  double _minEv = kIsWeb ? -2 : 0;
  double _maxEv = kIsWeb ? 2 : 0;
  bool _focusLocked = false;
  Offset? _focusMarker;
  Timer? _focusTimer;
  double _gestureZoom = 1;
  double _gestureEv = 0;
  double _gestureY = 0;
  bool _pinching = false;
  double? _pendingZoom;
  double? _pendingEv;
  Future<void>? _adjustments;
  bool _professionalMode = false;
  String _proParameter = 'ISO';
  bool _shutterPulse = false;
  Timer? _shutterTimer;
  String? _error;
  bool _foreground = true;
  bool _busy = false;
  bool _guidance = true;
  bool _guidanceFailed = false;
  FlashMode _flash = FlashMode.off;
  final _professional = ProfessionalCamera();
  Map<String, dynamic> _proCapabilities = {};
  int? _iso, _timeNs;
  int _whiteBalance = 1;
  double? _manualFocus;
  double _exposureStep = 1;
  bool _zoomExpanded = false;
  final _asr = SystemAsr();
  final _tts = SystemTts();
  bool _aiReady = false;
  String? _pendingWords;
  Completer<String?>? _sendChoice;
  Future<void> _refreshAi() async {
    final ready = await hasVoiceAi();
    if (mounted) setState(() => _aiReady = ready);
  }

  void _resolveSend(String? choice) {
    final pending = _sendChoice;
    _sendChoice = null;
    if (pending != null && !pending.isCompleted) pending.complete(choice);
  }

  bool _voiceListening = false;
  late bool _landscape = widget.initialPose?.landscape ?? false;
  Completer<void>? _hold;
  bool _asrStarted = false;
  bool _spokenGuidance = false;
  bool _speaking = false;
  int _speechSession = 0;
  String _voiceStatus = '试试“调到两倍”“构图怎么样”或“分析场景”。';
  String? _recognized;
  CameraAdvice? _suggestion;
  String? _lastAdvice;
  double? _light;
  final _subjectBounds = ValueNotifier<Rect?>(null);
  double? _suggestedZoom;
  int _revision = 0;
  int _listenSession = 0;
  int _pauseUntil = 0;
  Timer? _expiry;
  Timer? _feedback;
  bool _inVoiceSettings = false;
  final _feedbackPosition = ValueNotifier<double>(1);
  double _feedbackHeight = 0;

  bool get _voiceTools => _panel == _CameraPanel.voice;
  bool get _showFeedback =>
      _pendingWords != null ||
      _voiceListening ||
      (_readingScene && !_sceneDismissed) ||
      _suggestion != null ||
      (_feedback?.isActive ?? false);

  void _briefFeedback({bool long = false}) {
    _feedback?.cancel();
    _feedback = Timer(Duration(seconds: long ? 16 : 5), () {
      if (mounted) setState(() => _feedback = null);
    });
  }

  Timer? _speechRetry;
  String get _liveTip => _guidanceFailed
      ? '识别暂不可用，请重试智能引导'
      : !_guidance
      ? '智能引导已关闭'
      : _landscape
      ? (_cue == Cue.ready && _pose != null
            ? _pose!.action
            : landscapeTip(_cue))
      : _cue == Cue.waiting && _preferBody
      ? '把人物放进取景框'
      : _cue.label;
  // 用户接管后，即使又调回相同数值，也不能接受旧请求的结果。
  void _invalidateAdvice() {
    _pendingWords = null;
    _resolveSend(null);
    _revision++;
    // 失效的网络请求可稍后返回，但不能一直占用麦克风或清掉新请求。
    if (_readingScene) {
      _readingScene = false;
      _voiceStatus = '取景或参数已变化，请重新分析';
      if (_foreground) _briefFeedback();
    }
    _expiry?.cancel();
    _pauseUntil = _clock.elapsedMilliseconds + 1200;
    if (_suggestion != null) {
      _suggestion = null;
      _voiceStatus = '取景或参数已变化，请重新分析';
    }
  }

  void _interruptVoice() {
    _pendingWords = null;
    _listenSession++;
    _releaseHold(cancel: true);
    if (_voiceListening) {
      _voiceListening = false;
      _voiceStatus = "已停止识别";
      unawaited(_asr.stop().catchError((_) {}));
    }
  }

  void _reply(String message) {
    if (!mounted || !_foreground) return;
    _briefFeedback(long: message.length > 36);
    setState(() => _voiceStatus = message);
    _pauseUntil = _clock.elapsedMilliseconds + 3200;
    if (_spokenGuidance) unawaited(_speakGuidance(message, reply: true));
  }

  void _offer(CameraAdvice advice, {String prefix = ''}) {
    _expiry?.cancel();
    _suggestion = advice.actionable ? advice : null;
    _reply(
      '$prefix${advice.note}${advice.actionable ? "。建议：${advice.summary}" : ""}',
    );
    if (!advice.actionable) return;
    _expiry = Timer(const Duration(seconds: 45), () {
      if (mounted && _suggestion == advice) {
        setState(() {
          _suggestion = null;
          _briefFeedback();
          _voiceStatus = '建议已过期，请重新分析';
        });
      }
    });
  }

  void _localAdvice(String intent, {String prefix = '本地建议 · '}) {
    _invalidateAdvice();
    final cue = kIsWeb ? Cue.ready : _cue;
    final hasObservation =
        _guidance &&
        !_guidanceFailed &&
        _lastFrame >= 0 &&
        _clock.elapsedMilliseconds - _lastFrame <= 3000;
    if (!kIsWeb &&
        !hasObservation &&
        !RegExp(
          '太暗|提亮|太亮|拍不全|过曝|太远|太近|人物太小|逆光|脸黑|脸暗|电影|大片|人像|自拍|半身|落日|夕阳|晚霞|夜景|抓拍|运动|日落|剪影|滤镜|全身|特写|广角|星空|远山|阴天|日光|白炽灯|海边|森林|夜拍',
        ).hasMatch(intent) &&
        !PhotoFilter.values.any((f) => intent.contains(f.label))) {
      _reply('${prefix == "本地建议 · " ? "" : prefix}暂时没有可分析的取景画面，请开启或重试智能引导');
      return;
    }
    _offer(
      localAdvice(
        _controlSnapshot(),
        hasObservation || kIsWeb ? cue : Cue.waiting,
        intent: intent,
        light: hasObservation ? _light : null,
        suggestedZoom: hasObservation ? _suggestedZoom : null,
      ),
      prefix: kIsWeb ? '网页样片演示 · ' : prefix,
    );
  }

  Future<void> _acceptAdvice() async {
    final advice = _suggestion;
    if (advice == null) {
      _reply('没有可应用的建议，请先分析场景');
      return;
    }
    if (_busy ||
        _readingScene ||
        _capture != null ||
        !_foreground ||
        _adjustments != null ||
        _changingFocusLock) {
      return;
    }
    _expiry?.cancel();
    setState(() => _suggestion = null);
    final camera = _camera;
    try {
      if (advice.controls != null) await _applyControlRequest(advice.controls!);
      if (!mounted || !_foreground || camera != _camera || _capture != null) {
        return;
      }
      if (advice.filter case final look?) {
        _selectFilter(look.style, strength: look.strength.toDouble());
      }
      if (advice.pose != null) {
        setState(() {
          _pose = advice.pose;

          _resetGuide();
        });
      }
      final actual = advice.controls?.ev == null
          ? advice.summary
          : advice.summary.replaceFirst(
              RegExp(r'曝光 [+-]?[0-9.]+ EV'),
              describeControls(CameraControlRequest(ev: _ev)),
            );
      _reply('${kIsWeb ? "样片演示" : "已应用"} · $actual');
    } catch (_) {
      _reply('未能完整应用建议，请检查当前参数后重试');
    }
  }

  String? _lastSpoken;
  int _lastSpokenAt = -10000;
  bool _zoomAdjusted = false;
  double _minimumZoom = 1;
  double _maximumZoom = kIsWeb ? 2 : 1;
  double _zoom = 1;
  double _appliedZoom = 1;
  double _appliedEv = 0;
  Cue _cue = Cue.waiting;
  Cue? _candidate;
  int _candidateSince = 0;
  int _lastFrame = -1000;
  Rect? _steadySubject;
  int _steadySince = 0;

  FramingGuide get _guide => FramingGuide(
    selfie: _direction == CameraLensDirection.front,
    mirrored: _mirrorSelfie,
  );
  bool get _preferBody => !_guide.selfie || _pose != null;
  bool get _cameraAvailable => _camera != null || kIsWeb;
  PhotoBeauty get _photoBeauty => PhotoBeauty(
    smooth: (_beauty['磨皮'] ?? 0) / 100,
    brighten: (_beauty['提亮'] ?? 0) / 100,
    rosy: (_beauty['红润'] ?? 0) / 100,
  );

  bool get _needsBeautyFrames =>
      !kIsWeb &&
      !ui.ImageFilter.isShaderFilterSupported &&
      (_photoBeauty.enabled || _lut != null);
  bool get _filterPanel => _panel == _CameraPanel.filters;
  bool get _needsPreviewStream => _needsBeautyFrames || _filterPanel;

  void _setBeauty(Map<String, double> levels, {bool replace = false}) {
    if (_busy) return;
    final wasEnabled = _needsBeautyFrames;
    setState(() {
      if (replace) _beauty.clear();
      _beauty.addAll(levels);
    });
    if (wasEnabled == _needsBeautyFrames) return;
    if (!_needsBeautyFrames) _beautyFrames.clear();
    if (_capture == null && (_filterPanel || !_guidance || _guidanceFailed)) {
      unawaited(_enqueue(_syncPreviewStream));
    }
  }

  Future<void> _syncPreviewStream() async {
    final camera = _camera;
    if (kIsWeb ||
        camera == null ||
        !_foreground ||
        _capture != null ||
        _sceneFrame != null ||
        (_guidance && !_guidanceFailed && !_filterPanel)) {
      return;
    }
    if (_needsPreviewStream && !camera.value.isStreamingImages) {
      try {
        await camera.startImageStream((image) => _onFrame(camera, image));
      } on CameraException {
        if (mounted && _foreground) _show('取景效果暂不可用，拍摄后可继续调节');
      }
    } else if ((!_guidance || _filterPanel) &&
        !_needsPreviewStream &&
        camera.value.isStreamingImages) {
      await camera.stopImageStream();
    }
  }

  Future<void> _togglePanel(_CameraPanel panel) async {
    final previous = _panel;
    if (_voiceListening || previous == _CameraPanel.voice) {
      _interruptVoice();
      _invalidateAdvice();
    }
    setState(() {
      _zoomExpanded = false;
      if (panel != _CameraPanel.voice) {
        _feedback?.cancel();
        if (_suggestion != null || _readingScene) {
          _sceneDismissed = true;
          _invalidateAdvice();
        }
      }
      _panel = previous == panel ? null : panel;
      if (_panel == _CameraPanel.filters) _lastFilterSample = -100;
      if (panel == _CameraPanel.professional) _professionalMode = true;
      _originalPreview = false;
      _focusMarker = null;
    });
    if (kIsWeb || (!_filterPanel && previous != _CameraPanel.filters)) return;
    if (_filterPanel) {
      _clearGuideWatchdog();
      _speechRetry?.cancel();
    }
    if (previous == _CameraPanel.filters && _guidance && !_guidanceFailed) {
      await _enqueue(_startGuide);
    } else {
      await _enqueue(_syncPreviewStream);
    }
  }

  void _setSubject(bool landscape) {
    if (_landscape == landscape || _busy) return;
    _interruptVoice();
    _speechSession++;
    _speaking = false;
    _speechRetry?.cancel();
    if (!kIsWeb) unawaited(_tts.stop().catchError((_) {}));
    _clearGuideWatchdog();
    setState(() {
      _landscape = landscape;
      _pose = null;
      _lastAdvice = null;
      _recognized = null;
      _guidanceFailed = false;
      _resetGuide();
      _voiceStatus = landscape ? '风景模式 · 可询问构图和曝光' : '人像模式 · 可询问姿势和构图';
    });
    if (landscape) _setBeauty({}, replace: true);
    if (_guidance && !kIsWeb) unawaited(_enqueue(_startGuide));
  }

  Future<void> _pickReference() async {
    final photo = await pickPhoto(context, thumbnail: true);
    if (photo == null || !mounted) return;
    try {
      final jpeg = await compute(compressPosePhoto, photo.bytes);
      if (!mounted) return;
      setState(() {
        _pose = PosePreset.personal(
          'temporary',
          '自选参考图',
          '按参考图调整构图',
          false,
          jpeg,
          landscape: _landscape,
        );
        _resetGuide();
      });
      _reply('已选参考图，提问时可选择「画面+样图」');
    } catch (_) {
      if (mounted) _show('无法读取参考图');
    }
  }

  Future<void> _selectPose() async {
    final selection = await showPoseLibrary(
      context,
      current: _pose,
      onClear: () {
        setState(() {
          _pose = null;

          _resetGuide();
        });
        unawaited(_tts.stop().catchError((_) {}));
      },
    );
    if (selection == null || !mounted) return;
    _invalidateAdvice();
    _setSubject(selection.landscape);
    setState(() {
      _pose = selection;

      _resetGuide();
    });
    unawaited(_speakGuidance(selection.action));
  }

  Future<void> _analyseScene({String? question, String? confirmed}) async {
    question ??= _landscape ? '看看当前场景，如何调整风景构图、光线和参数？' : '看看当前场景，如何调整镜头、姿势和参数？';
    if (_readingScene ||
        _busy ||
        _voiceListening ||
        _capture != null ||
        !_foreground) {
      return;
    }
    if (kIsWeb) {
      if (question.contains('场景')) {
        _offer(
          const CameraAdvice(
            '试试拉近画面，减少背景干扰',
            controls: CameraControlRequest(zoom: 1.5, ev: .3),
          ),
          prefix: '网页样片示例 · ',
        );
      } else {
        _localAdvice(question);
      }
      return;
    }
    final camera = _camera;
    if (camera == null) return;
    _invalidateAdvice();
    final revision = _revision;
    bool valid() =>
        mounted &&
        _foreground &&
        _camera == camera &&
        _capture == null &&
        revision == _revision;
    setState(() {
      _sceneDismissed = false;
      _readingScene = true;
      _voiceStatus = '正在准备场景分析…';
    });
    try {
      final config = await readSceneSettings();
      if (!mounted || !valid()) return;
      if (config == null) {
        _localAdvice(question, prefix: '请在设置中配置视觉 AI。当前为本地建议 · ');
        return;
      }
      final previous = _lastAdvice;
      String? send = confirmed;
      if (send == null) {
        final choice = Completer<String?>();
        setState(() => _sendChoice = choice);
        send = await choice.future;
      }
      if (!valid()) return;
      if (send == null || send == 'local') {
        if (send == 'local') {
          _localAdvice(question);
        } else {
          _reply('已取消发送');
        }
        return;
      }
      final state = _controlSnapshot();
      final pose = _pose;
      final reference = send == 'text' || pose == null
          ? null
          : pose.jpeg ??
                await compute(
                  compressPosePhoto,
                  Uint8List.sublistView(await rootBundle.load(pose.assetPath)),
                );
      if (!valid()) return;
      if (send == 'text' || send == 'reference') {
        setState(() => _voiceStatus = '正在思考…');
        final answer = await requestSceneAdvice(
          config,
          null,
          reference: reference,
          state: state,
          question: question,
          previous: previous,
        );
        if (!valid()) return;
        _lastAdvice = '$question → ${answer.note} ${answer.summary}';
        _offer(answer, prefix: '拍照助手 · ');
        return;
      }
      setState(() => _voiceStatus = '正在分析画面…');
      final sample = Completer<CameraImage>();
      _sceneFrame = sample;
      final temporary = !_guidance || _guidanceFailed;
      CameraImage image;
      try {
        if (!camera.value.isStreamingImages) {
          // 仅串行化相机帧流的启停，不让模型网络请求占用快门队列。
          await _enqueue(() async {
            if (valid() && !camera.value.isStreamingImages) {
              await camera.startImageStream((frame) => _onFrame(camera, frame));
            }
          });
          if (!valid()) return;
        }
        image = await sample.future.timeout(const Duration(seconds: 4));
      } finally {
        if (identical(_sceneFrame, sample)) _sceneFrame = null;
        if (temporary) {
          await _enqueue(() async {
            if (_camera == camera &&
                _sceneFrame == null &&
                camera.value.isStreamingImages &&
                (!_guidance || _guidanceFailed) &&
                !_needsPreviewStream) {
              await camera.stopImageStream();
            }
          });
        }
      }
      if (!valid()) return;
      final input = (await _faceFraming.prepareFrame(image, camera)).input;
      if (!valid()) return;
      final jpeg = await compute(encodeScenePreview, (
        frame: pixelsFromInput(input, android: Platform.isAndroid),
        ratio: _aspect.portraitRatio,
        mirror: Platform.isAndroid && _guide.selfie && _mirrorSelfie,
      ));
      if (!valid()) return;
      final advice = await requestSceneAdvice(
        config,
        jpeg,
        reference: reference,
        state: state,
        question: question,
        previous: previous,
      );
      if (!valid()) return;
      _lastAdvice = '${advice.note} ${advice.summary}';
      _offer(advice, prefix: '场景 AI · ');
    } catch (error) {
      if (valid()) {
        final why = error is FormatException && error.source == null
            ? error.message
            : '视觉 AI 暂不可用';
        _localAdvice(question, prefix: '$why，使用本地建议 · ');
      }
    } finally {
      if (mounted && revision == _revision) {
        setState(() => _readingScene = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_refreshAi());
    unawaited(_refreshGallery());
    widget.controls?.attach(_applyControlRequest, _controlSnapshot);
    if (!kIsWeb) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(_perform(() => _open(_direction)));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(_refreshGallery());
      unawaited(
        _enqueue(() async {
          if (_camera == null && _capture == null && _error == null) {
            await _open(_direction);
          }
        }),
      );
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      _speechSession++;
      _speaking = false;
      _invalidateAdvice();
      _interruptVoice();
      _lastAdvice = null;
      unawaited(_tts.stop().catchError((_) {}));
      unawaited(_enqueue(_release));
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    // 串行处理生命周期和相机操作，避免新镜头与正在释放的镜头争用。
    final next = _operations.then((_) async {
      if (!mounted) return;
      try {
        await action();
      } catch (error) {
        if (mounted && _foreground) _show(_message(error));
      }
    });
    _operations = next;
    return next;
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy || !_foreground) return;
    setState(() => _busy = true);
    await _enqueue(action);
    if (mounted) setState(() => _busy = false);
  }

  String _message(Object error) {
    if (error is CameraException) {
      return switch (error.code) {
        'CameraAccessDenied' ||
        'CameraAccessDeniedWithoutPrompt' => '请在系统设置中允许使用相机',
        'CameraAccessRestricted' => '这台设备限制了相机使用',
        'NoCamera' => '这台设备没有可用的相机',
        'capture' => '拍照失败，请再试一次',
        _ => '相机暂不可用，请重试',
      };
    }
    if (error is PlatformException) {
      return switch (error.code) {
        'gallery_permission' => '请允许存储权限后再保存',
        'gallery_open' => '当前没有可打开的相册',
        'filter_export' => '滤镜保存失败，可以重试或选原图保存',
        _ => '保存失败，照片仍可重试保存',
      };
    }
    return '操作未完成，请重试';
  }

  void _show(String text) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _release() async {
    _focusRequest++;
    _pendingZoom = null;
    _pendingEv = null;
    _focusTimer?.cancel();
    _clearGuideWatchdog();
    final previous = _camera;
    if (mounted) {
      _beautyFrames.clear();
      _filterSample.clear();
      _lastFilterSample = -100;
    }
    _camera = null;
    if (mounted && previous != null) setState(() {});
    await previous?.dispose();
  }

  Future<void> _open(CameraLensDirection wanted) async {
    if (!_foreground || !mounted) return;
    setState(() => _error = null);
    await _release();
    CameraController? pending;
    try {
      final cameras = _cameras ??= await availableCameras();
      if (cameras.isEmpty) throw CameraException('NoCamera', null);
      final description = cameras.firstWhere(
        (camera) => camera.lensDirection == wanted,
        orElse: () => cameras.first,
      );
      pending = CameraController(
        description,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.yuv420
            : ImageFormatGroup.bgra8888,
      );
      await pending.initialize();
      await pending.lockCaptureOrientation(DeviceOrientation.portraitUp);
      final (minimum, maximum) = await _zoomRange(pending);
      final (minEv, maxEv) = await _exposureRange(pending);
      final capabilities = await _professional.capabilities(description.name);
      var exposureStep = 1.0;
      try {
        exposureStep = await pending.getExposureOffsetStepSize();
      } on CameraException {
        /* 不支持曝光调节的镜头仍允许手动拍照。 */
      }
      if (!mounted || !_foreground) return;
      final defaultZoom = 1.0.clamp(minimum, maximum).toDouble();
      setState(() {
        _camera = pending;
        _direction = description.lensDirection;
        _minimumZoom = minimum;
        _maximumZoom = maximum;
        _minEv = minEv;
        _maxEv = maxEv;
        _ev = 0;
        _appliedEv = 0;
        _focusLocked = false;
        _focusMarker = null;
        _zoom = defaultZoom;
        _zoomDisplay.value = defaultZoom;
        _appliedZoom = defaultZoom;
        _flash = FlashMode.off;
        _proCapabilities = capabilities;
        _exposureStep = exposureStep;
        _iso = null;
        _timeNs = null;
        _whiteBalance = 1;
        _manualFocus = null;
        _guidanceFailed = false;
        _zoomAdjusted = false;
        _resetGuide();
      });
      pending = null;
      await _startGuide();
      await _syncPreviewStream();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      await pending?.dispose();
    }
  }

  Future<(double, double)> _zoomRange(CameraController camera) async {
    try {
      return (await camera.getMinZoomLevel(), await camera.getMaxZoomLevel());
    } on CameraException {
      return (1.0, 1.0);
    }
  }

  Future<(double, double)> _exposureRange(CameraController camera) async {
    try {
      return (
        math.max(-3.0, await camera.getMinExposureOffset()),
        math.min(3.0, await camera.getMaxExposureOffset()),
      );
    } on CameraException {
      return (0.0, 0.0);
    }
  }

  Future<void> _switch() => _perform(() async {
    _invalidateAdvice();
    _interruptVoice();
    _lastAdvice = null;
    final previous = _direction;
    final next = previous == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    if (kIsWeb) {
      setState(() => _direction = next);
      return;
    }
    await _open(next);
    if (_error != null && _foreground && mounted) {
      await _open(previous);
      if (_camera != null && mounted) _show('暂时无法切换相机');
    }
  });

  void _resetGuide() {
    _invalidateAdvice();
    _light = null;
    _lastFrame = -1000;
    _subjectBounds.value = null;
    _suggestedZoom = null;
    _lastSpoken = null;
    _cue = Cue.waiting;
    _candidate = null;
    _steadySubject = null;
    _steadySince = 0;
  }

  Future<void> _startGuide() async {
    final camera = _camera;
    if (camera == null ||
        !_foreground ||
        !_guidance ||
        _guidanceFailed ||
        _filterPanel ||
        _capture != null) {
      return;
    }
    try {
      final session = ++_guideSession;
      _frameErrors = 0;
      if (!camera.value.isStreamingImages) {
        await camera.startImageStream((image) => _onFrame(camera, image));
      }
      _watchForFrames(camera, session);
    } catch (error) {
      _guideFailed(camera, '启动相机帧流失败', error);
    }
  }

  void _clearGuideWatchdog() {
    _guideWatchdog?.cancel();
    _guideSession++;
  }

  void _watchForFrames(CameraController camera, int session) {
    _guideWatchdog?.cancel();
    _guideWatchdog = Timer(const Duration(seconds: 5), () {
      if (_guideSession == session &&
          _foreground &&
          _guidance &&
          !_busy &&
          _capture == null) {
        _guideFailed(camera, '未收到可分析的相机帧');
      }
    });
  }

  void _guideFailed(CameraController camera, String stage, [Object? error]) {
    if (!mounted || _camera != camera) return;
    debugPrint('SmartPhoto guide: $stage${error == null ? '' : ' ($error)'}');
    setState(() => _guidanceFailed = true);
  }

  void _onFrame(CameraController camera, CameraImage image) {
    if (mounted &&
        _foreground &&
        _capture == null &&
        _camera == camera &&
        !_browsingLuts &&
        _needsBeautyFrames) {
      unawaited(_beautyFrames.submit(image));
    }
    final sample = _sceneFrame;
    if (sample != null &&
        !sample.isCompleted &&
        _foreground &&
        _camera == camera) {
      sample.complete(image);
    }
    // 只分析最近的一帧，较慢的推理不会堆积后续取景帧。
    final now = _clock.elapsedMilliseconds;
    if (mounted &&
        _foreground &&
        _capture == null &&
        _camera == camera &&
        !_browsingLuts &&
        _panel == _CameraPanel.filters &&
        now - _lastFilterSample >= 100) {
      // 色卡共享一张低分辨率实时帧，主取景纹理按相机帧率更新。
      _lastFilterSample = now;
      unawaited(_filterSample.submit(image));
    }
    if (!mounted ||
        !_foreground ||
        !_guidance ||
        _camera != camera ||
        _guidanceFailed ||
        _capture != null ||
        _busy ||
        _analysis != null ||
        _filterPanel ||
        now - _lastFrame < (_needsBeautyFrames ? 450 : 220) ||
        _viewport.isEmpty) {
      return;
    }
    _lastFrame = now;
    _analysis = _analyse(camera, image, _viewport, _guideSession).whenComplete(
      () {
        _analysis = null;
      },
    );
  }

  void _updateCue(Cue next, int now) {
    if (_candidate != next) {
      _candidate = next;
      _candidateSince = now;
    } else if (now - _candidateSince >= 360 && _cue != next) {
      setState(() => _cue = next);
      _speechRetry?.cancel();
      _speechRetry = Timer(const Duration(milliseconds: 350), _speakCurrentCue);
    }
  }

  Future<void> _analyse(
    CameraController camera,
    CameraImage image,
    Size viewport,
    int session,
  ) async {
    try {
      // 风景只采样亮度，不触发人脸和人体推理。
      if (_landscape) {
        final light = FaceFraming.measureLight(image);
        _light = light;
        _watchForFrames(camera, session);
        _updateCue(
          light < 64
              ? Cue.tooDark
              : light > 207
              ? Cue.tooBright
              : Cue.ready,
          _clock.elapsedMilliseconds,
        );
        return;
      }
      final observation = await _faceFraming.observe(
        image,
        camera,
        viewport,
        preferBody: _preferBody && _pose != PosePreset.profile,
        mirrorPreview: _mirrorSelfie,
      );
      final (:face, :body, :light, :yaw, :pitch) = observation;
      if (!mounted ||
          session != _guideSession ||
          !_foreground ||
          _camera != camera ||
          !_guidance ||
          _capture != null ||
          _busy) {
        return;
      }
      _frameErrors = 0;
      _watchForFrames(camera, session);
      final now = _clock.elapsedMilliseconds;
      final needsLegs = _pose?.needsLegs ?? false;
      _light = light;
      final framing = body != null
          ? _guide.evaluateBody(body, needsLegs: needsLegs)
          : needsLegs && face != null
          ? Cue.showFeet
          : _guide.evaluate(face);
      final next = light < 38
          ? Cue.tooDark
          : light > 232
          ? Cue.tooBright
          : _guide.poseCue(
              framing,
              // 用户换图或改写动作后，原模板的肩部、侧脸等要求可能已不适用。
              pose: PosePreset.values.contains(_pose) ? _pose?.id : null,
              body: body,
              yaw: yaw,
              pitch: pitch,
            );
      _updateCue(next, now);
      // 人体检测与人脸检测互斥，优先用实际肩胯中心和头脚范围定位。
      final bounds = body == null
          ? face
          : Rect.fromLTRB(
              body.centerX - .12,
              body.top,
              body.centerX + .12,
              body.bottom ?? body.top + .42,
            );
      _subjectBounds.value = bounds;
      if (bounds == null ||
          _zoomAdjusted ||
          next != _cue ||
          !const {Cue.closer, Cue.farther, Cue.showFeet}.contains(next)) {
        _steadySubject = null;
        _setSuggestedZoom(null);
        return;
      }
      final previous = _steadySubject;
      if (previous == null ||
          (previous.center - bounds.center).distance > .045 ||
          (previous.width - bounds.width).abs() > .025 ||
          (previous.height - bounds.height).abs() > .045) {
        _steadySubject = bounds;
        _steadySince = now;
        _setSuggestedZoom(null);
        return;
      }
      if (now - _steadySince < 850) return;
      final target = next != Cue.closer
          ? math.max(_minimumZoom, _zoom / 1.25)
          : face != null
          ? _guide.automaticZoom(face, _zoom, _maximumZoom)
          : math.min(
              _maximumZoom,
              _zoom * (.74 / bounds.height).clamp(1.0, 1.35),
            );
      _setSuggestedZoom(
        target != null && (target - _zoom).abs() >= .08 ? target : null,
      );
    } catch (error) {
      if (session == _guideSession && ++_frameErrors >= 3) {
        _guideFailed(
          camera,
          '分析 ${image.width}×${image.height} / format ${image.format.raw} / ${image.planes.length} planes 失败',
          error,
        );
      }
    }
  }

  Future<void> _toggleGuide() => _perform(() async {
    final camera = _camera;
    setState(() {
      _guidance = !_guidance;
      _guidanceFailed = false;
      _resetGuide();
    });
    if (kIsWeb) return;
    if (_guidance) {
      await _startGuide();
    } else if (camera?.value.isStreamingImages ?? false) {
      _clearGuideWatchdog();
      if (!_needsPreviewStream) await camera!.stopImageStream();
    }
  });

  Future<void> _retryGuide() => _perform(() async {
    final camera = _camera;
    if (camera == null) return;
    _clearGuideWatchdog();
    if (camera.value.isStreamingImages) await camera.stopImageStream();
    setState(() {
      _guidanceFailed = false;
      _resetGuide();
    });
    await _startGuide();
  });

  void _setSuggestedZoom(double? value) {
    if (value != _suggestedZoom) setState(() => _suggestedZoom = value);
  }

  Future<void> _manualZoom(double target) {
    if (_busy || !_foreground || _capture != null) return Future.value();
    _invalidateAdvice();
    _zoomAdjusted = true;
    _setSuggestedZoom(null);
    _pendingZoom = target.clamp(_minimumZoom, _maximumZoom).toDouble();
    _zoom = _pendingZoom!;
    _zoomDisplay.value = _zoom;
    return _flushAdjustments();
  }

  Future<void> _flushAdjustments() {
    // 高频手势只保留最新目标，硬件调用仍通过相机队列串行执行。
    return _adjustments ??=
        _enqueue(() async {
          final camera = _camera;
          while (mounted &&
              _foreground &&
              camera == _camera &&
              _capture == null &&
              (_pendingZoom != null || _pendingEv != null)) {
            final zoom = _pendingZoom, ev = _pendingEv;
            _pendingZoom = null;
            _pendingEv = null;
            try {
              if (zoom != null && camera != null) {
                await camera.setZoomLevel(zoom);
                _appliedZoom = zoom;
              }
              if (ev != null && camera != null) {
                final returned = await camera.setExposureOffset(ev);
                final applied = ProfessionalCamera.exposureEv(
                  returned,
                  _exposureStep,
                );
                _appliedEv = applied;
                if (mounted && camera == _camera && _pendingEv == null) {
                  setState(() => _ev = applied);
                }
              }
            } on CameraException {
              _pendingZoom = null;
              _pendingEv = null;
              if (mounted && camera == _camera) {
                setState(() {
                  _zoom = _appliedZoom;
                  _zoomDisplay.value = _zoom;
                  _ev = _appliedEv;
                });
              }
              if (mounted) _show('当前镜头未能完成调节，请重试');
              break;
            }
          }
          _steadySubject = null;
          _candidate = null;
        }).whenComplete(() {
          _adjustments = null;
          if (mounted &&
              _foreground &&
              _capture == null &&
              _camera != null &&
              (_pendingZoom != null || _pendingEv != null)) {
            unawaited(_flushAdjustments());
          }
        });
  }

  void _changeAspect() => setState(() {
    if (_voiceListening) _interruptVoice();
    _aspect =
        PhotoAspect.values[(_aspect.index + 1) % PhotoAspect.values.length];
    _resetGuide();
  });

  Future<void> _setExposure(double value) {
    if (_busy ||
        !_foreground ||
        _capture != null ||
        _maxEv <= _minEv ||
        _iso != null) {
      return Future.value();
    }
    _invalidateAdvice();
    _pendingEv = value.clamp(_minEv, _maxEv).toDouble();
    setState(() => _ev = _pendingEv!);
    return _flushAdjustments();
  }

  void _hideFocusLater() {
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && !_focusLocked) setState(() => _focusMarker = null);
    });
  }

  void _gestureStart(ScaleStartDetails details) {
    _gestureZoom = _zoom;
    _gestureEv = _ev;
    _gestureY = details.localFocalPoint.dy;
    _pinching = details.pointerCount > 1;
    _focusTimer?.cancel();
  }

  void _gestureUpdate(ScaleUpdateDetails details) {
    if (_busy || (_panel != null && !_voiceTools)) return;
    if (details.pointerCount > 1) {
      _pinching = true;
      unawaited(_manualZoom(_gestureZoom * details.scale));
    } else if (!_pinching && _focusMarker != null) {
      final delta =
          (_gestureY - details.localFocalPoint.dy) /
          math.max(1, _viewport.height);
      unawaited(_setExposure(_gestureEv + delta * (_maxEv - _minEv) * 2));
    }
  }

  Future<void> _toggleFocusLock() async {
    if (_busy || !_foreground || _changingFocusLock) return;
    _invalidateAdvice();
    _changingFocusLock = true;
    _focusRequest++;
    try {
      if (kIsWeb) {
        setState(() => _focusLocked = !_focusLocked);
        return;
      }
      final camera = _camera;
      if (camera == null) return;
      final lock = !_focusLocked;
      await camera.setFocusMode(lock ? FocusMode.locked : FocusMode.auto);
      if (mounted && camera == _camera) setState(() => _focusLocked = lock);
    } catch (_) {
      if (mounted && _foreground) _show("对焦锁定未完成，请重试");
    } finally {
      _changingFocusLock = false;
    }
  }

  Future<void> _focusAt(Offset position, Size view, Size preview) async {
    if (_busy || !_foreground || _capture != null) return;
    // 新点位直接替换原生 AF 请求；旧请求完成后不能再次修改测光点。
    final request = ++_focusRequest;
    try {
      final camera = _camera;
      if (_focusLocked || !_foreground) return;
      setState(() => _focusMarker = position);
      unawaited(HapticFeedback.selectionClick());
      _hideFocusLater();
      if (camera == null) return;
      final scale = math.max(
        view.width / preview.width,
        view.height / preview.height,
      );
      final visualPoint = Offset(
        ((position.dx + (preview.width * scale - view.width) / 2) /
                (preview.width * scale))
            .clamp(0, 1)
            .toDouble(),
        ((position.dy + (preview.height * scale - view.height) / 2) /
                (preview.height * scale))
            .clamp(0, 1)
            .toDouble(),
      );
      final point = _guide.selfie && !_mirrorSelfie
          ? Offset(1 - visualPoint.dx, visualPoint.dy)
          : visualPoint;
      if (!camera.value.focusPointSupported &&
          !camera.value.exposurePointSupported) {
        return;
      }
      if (camera.value.focusPointSupported) await camera.setFocusPoint(point);
      if (!mounted ||
          !_foreground ||
          camera != _camera ||
          request != _focusRequest) {
        return;
      }
      if (camera.value.exposurePointSupported) {
        await camera.setExposurePoint(point);
      }
      if (!mounted || camera != _camera) return;
      _hideFocusLater();
    } catch (_) {
      // 对焦等待硬件收敛时不占用拍摄队列，也不禁用界面。
    }
  }

  Map<String, dynamic> _controlSnapshot() => {
    'available': _cameraAvailable && _foreground && _capture == null,
    'busy': _busy,
    'zoom': _zoom,
    'zoomMin': _minimumZoom,
    'zoomMax': _maximumZoom,
    'ev': _ev,
    'evMin': _minEv,
    'evMax': _maxEv,
    'evStep': _exposureStep,
    'flash': _flash.name,
    'lens': _direction.name,
    'filter': _lut == null ? _filter.label : '自定义 LUT',
    'filterStrength': _filter == PhotoFilter.original && _lut == null
        ? 0
        : _filterStrength.round(),
    'mode': _professionalMode ? '专业' : '简洁',
    if (_guidance &&
        !_guidanceFailed &&
        _lastFrame >= 0 &&
        _clock.elapsedMilliseconds - _lastFrame < 3000) ...{
      'meanLuma': _light,
      'framing': _liveTip,
    },
    'mirrorPreview': _guide.selfie && _mirrorSelfie,
    'aspect': _aspect.label,
    'subject': _landscape ? 'landscape' : 'portrait',
    'pose': _pose?.id,
    if (_pose != null) 'poseInstruction': _pose!.action,
    'focusLocked': _focusLocked,
    'iso': _iso,
    'exposureTimeNs': _timeNs,
    'whiteBalance': _whiteBalance,
    'focusDiopters': _manualFocus,
    'capabilities': Map<String, dynamic>.from(_proCapabilities),
  };

  Future<void> _submitControl(CameraControlRequest request) async {
    try {
      await _applyControlRequest(request);
    } catch (error) {
      if (mounted) {
        _show(
          error is PlatformException
              ? error.message ?? '相机未接受设置'
              : error.toString(),
        );
      }
    }
  }

  Future<void> _applyControlRequest(CameraControlRequest request) async {
    if (_busy ||
        !_foreground ||
        _capture != null ||
        !_cameraAvailable ||
        _changingFocusLock) {
      throw StateError('当前相机忙或不可调节');
    }
    void check(double? value, double min, double max, String label) {
      if (value != null && (!value.isFinite || value < min || value > max)) {
        throw ArgumentError('$label 超出设备范围');
      }
    }

    check(request.zoom, _minimumZoom, _maximumZoom, '变焦');
    check(request.ev, _minEv, _maxEv, 'EV');
    final wantsManual = request.iso != null || request.exposureTimeNs != null;
    if (wantsManual &&
        (_proCapabilities['manual'] != true ||
            request.autoExposure ||
            request.ev != null ||
            (request.flash != null && request.flash != 'off'))) {
      throw ArgumentError('手动曝光需要设备支持，且不能同时设置 EV 或闪光');
    }
    if (request.ev != null && _iso != null && !request.autoExposure) {
      throw StateError('请先切回自动曝光，再调整 EV');
    }
    if (request.autoFocus && request.focusDiopters != null) {
      throw ArgumentError('不能同时设置自动和手动对焦');
    }
    final iso = wantsManual
        ? request.iso ??
              _iso ??
              100.clamp(
                (_proCapabilities['isoMin'] as num).toInt(),
                (_proCapabilities['isoMax'] as num).toInt(),
              )
        : null;
    final time = wantsManual
        ? request.exposureTimeNs ??
              _timeNs ??
              8000000.clamp(
                (_proCapabilities['timeMin'] as num).toInt(),
                (_proCapabilities['timeMax'] as num).toInt(),
              )
        : null;
    if (wantsManual) {
      check(
        iso!.toDouble(),
        (_proCapabilities['isoMin'] as num).toDouble(),
        (_proCapabilities['isoMax'] as num).toDouble(),
        'ISO',
      );
      check(
        time!.toDouble(),
        (_proCapabilities['timeMin'] as num).toDouble(),
        (_proCapabilities['timeMax'] as num).toDouble(),
        '快门',
      );
    }
    if (request.whiteBalance != null &&
        !((_proCapabilities['wbModes'] as List?) ?? []).contains(
          request.whiteBalance,
        )) {
      throw ArgumentError('当前镜头不支持此白平衡');
    }
    check(
      request.focusDiopters,
      0,
      (_proCapabilities['focusMax'] as num?)?.toDouble() ?? 0,
      '手动对焦',
    );
    if (request.focusDiopters != null &&
        ((_proCapabilities['focusMax'] as num?)?.toDouble() ?? 0) <= 0) {
      throw UnsupportedError('当前镜头不支持手动对焦');
    }
    final flash = request.flash == null
        ? null
        : FlashMode.values.where((v) => v.name == request.flash).firstOrNull;
    if (request.flash != null && flash == null) throw ArgumentError('无效闪光模式');
    if (flash != null && flash != FlashMode.off && _guide.selfie) {
      throw StateError('前摄不支持此闪光模式');
    }
    if (_proCapabilities['flash'] == false &&
        flash != null &&
        flash != FlashMode.off) {
      throw StateError('此镜头不支持闪光灯');
    }
    _invalidateAdvice();
    if (kIsWeb) {
      if (wantsManual ||
          request.whiteBalance != null ||
          request.focusDiopters != null) {
        throw UnsupportedError('请在手机上使用专业参数');
      }
      setState(() {
        if (request.zoom != null) {
          _zoomDisplay.value = _zoom = request.zoom!;
        }
        if (request.ev != null) _ev = request.ev!;
        if (flash != null) _flash = flash;
        if (request.autoFocus) _focusLocked = false;
      });
      return;
    }
    Object? failure;
    StackTrace? failureStack;
    setState(() => _busy = true);
    await _enqueue(() async {
      try {
        final camera = _camera;
        if (camera == null || !_foreground) throw StateError('相机会话已结束');
        final auto =
            request.autoExposure ||
            (flash != null && flash != FlashMode.off && _iso != null);
        final pro = <String, dynamic>{
          if (auto && _iso != null) 'auto': true,
          if (wantsManual) ...{'iso': iso, 'timeNs': time},
          if (request.whiteBalance != null) 'wb': request.whiteBalance,
          if (request.focusDiopters != null) 'focus': request.focusDiopters,
          if (request.autoFocus && _manualFocus != null) 'focusAuto': true,
        };
        if (wantsManual && _flash != FlashMode.off) {
          await camera.setFlashMode(FlashMode.off);
          _flash = FlashMode.off;
        }
        if (pro.isNotEmpty) await _professional.apply(pro);
        if (!mounted || !_foreground || camera != _camera) {
          throw StateError('相机会话已结束');
        }
        // 分步记录硬件已经接受的设置，后续倍率或闪光失败时仍能正确反映手动模式。
        setState(() {
          if (auto) {
            _iso = null;
            _timeNs = null;
          }
          if (wantsManual) {
            _iso = iso;
            _timeNs = time;
            _flash = FlashMode.off;
          }
          if (request.whiteBalance != null) {
            _whiteBalance = request.whiteBalance!;
          }
          if (request.focusDiopters != null) {
            _manualFocus = request.focusDiopters;
            _focusLocked = true;
          }
          if (request.autoFocus && _manualFocus != null) {
            _manualFocus = null;
            _focusLocked = false;
          }
        });
        if (request.autoFocus) {
          await camera.setFocusMode(FocusMode.auto);
          _focusLocked = false;
        }
        if (request.ev != null) {
          final returned = await camera.setExposureOffset(request.ev!);
          _ev = _appliedEv = ProfessionalCamera.exposureEv(
            returned,
            _exposureStep,
          );
        }
        if (request.zoom != null) {
          await camera.setZoomLevel(request.zoom!);
          _zoom = _appliedZoom = request.zoom!;
          if (mounted) _zoomDisplay.value = _zoom;
          _suggestedZoom = null;
          _zoomAdjusted = true;
        }
        if (flash != null) await camera.setFlashMode(flash);
        if (!mounted || camera != _camera || !_foreground) {
          throw StateError('相机会话已结束');
        }
        if (flash != null) _flash = flash;
      } catch (error, stack) {
        failure = error;
        failureStack = stack;
      }
    });
    if (mounted) setState(() => _busy = false);
    if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);
    if (!mounted || !_foreground) throw StateError('相机会话已结束');
  }

  Future<void> _takePhoto() => _perform(() async {
    if (_capture != null) return;
    _interruptVoice();
    _invalidateAdvice();
    _lastAdvice = null;
    _originalPreview = false;
    _reviewBeauty = _panel == _CameraPanel.beauty;
    _speechSession++;
    _speaking = false;
    await _asr.stop().catchError((_) {});
    await _tts.stop().catchError((_) {});
    final camera = _camera;
    if (!kIsWeb && (camera == null || !camera.value.isInitialized)) {
      return;
    }
    for (var remaining = _delay; remaining > 0; remaining--) {
      if (!mounted || !_foreground || _camera != camera) break;
      setState(() => _countdown = remaining);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (mounted && _countdown != 0) setState(() => _countdown = 0);
    if (!mounted || !_foreground || _camera != camera) return;
    if (kIsWeb) {
      setState(() => _capture = XFile(photoCover));
      return;
    }
    if (camera == null) return;
    try {
      unawaited(HapticFeedback.mediumImpact());
      setState(() => _shutterPulse = true);
      _shutterTimer?.cancel();
      _shutterTimer = Timer(const Duration(milliseconds: 120), () {
        if (mounted) setState(() => _shutterPulse = false);
      });
      _clearGuideWatchdog();
      if (camera.value.isStreamingImages) await camera.stopImageStream();
      if (!mounted || !_foreground) return;
      _beautyFrames.clear();
      final photo = await camera.takePicture();
      if (!mounted) {
        unawaited(_remove(photo));
        return;
      }
      setState(() => _capture = photo);
      try {
        await camera.pausePreview();
      } on CameraException {
        // The captured image remains available for review.
      }
    } on CameraException {
      await _startGuide();
      await _syncPreviewStream();
      throw CameraException('capture', null);
    }
  });

  Future<void> _returnToCamera() async {
    if (!mounted) return;
    setState(() {
      _capture = null;
      _originalPreview = false;
      _resetGuide();
    });
    if (kIsWeb) return;
    final camera = _camera;
    if (camera == null) {
      await _open(_direction);
    } else {
      try {
        if (camera.value.isPreviewPaused) await camera.resumePreview();
        await _startGuide();
        await _syncPreviewStream();
      } on CameraException {
        await _open(_direction);
      }
    }
  }

  Future<void> _retake() => _perform(() async {
    final previous = _capture;
    await _returnToCamera();
    unawaited(_remove(previous));
  });

  Future<void> _save() => _perform(() async {
    final photo = _capture;
    if (photo == null) return;
    if (kIsWeb) {
      await _returnToCamera();
      if (mounted) _show('网页预览已确认，实际保存请在手机上使用');
      return;
    }
    final filter = _filter;
    final output = XFile('${photo.path}.filtered.jpg');
    try {
      if (output != photo) {
        try {
          await compute(exportCameraPhoto, (
            filter: filter,
            lut: _lut?.cube,
            input: photo.path,
            output: output.path,
            strength: _filterStrength / 100,
            aspect: _aspect,
            beauty: _photoBeauty,
            mirror: _guide.selfie && _mirrorSelfie,
          ));
        } catch (error) {
          debugPrint('SmartPhoto filter export: $error');
          throw PlatformException(code: 'filter_export');
        }
      }
      await _gallery.invokeMethod<void>('save', output.path);
    } catch (_) {
      if (output != photo) await _remove(output);
      rethrow;
    }
    final previous = _thumbnail;
    _thumbnail = output;
    _galleryPreview = null;
    unawaited(_refreshGallery());
    await _returnToCamera();
    if (output != photo) unawaited(_remove(photo));
    unawaited(_remove(previous));
    if (mounted) _show('已保存到相册');
  });

  Future<void> _openGallery() => _perform(() async {
    if (kIsWeb) {
      _show('系统相册在手机上打开');
    } else if (Platform.isAndroid) {
      await _gallery.invokeMethod<void>('open');
    } else if (_thumbnail != null && mounted) {
      await showDialog<void>(
        context: context,
        builder: (dialog) => Dialog(
          child: GestureDetector(
            onTap: () => Navigator.of(dialog).pop(),
            child: Image.file(File(_thumbnail!.path)),
          ),
        ),
      );
    } else if (mounted) {
      _show('拍照保存后，这里会显示刚拍的照片');
    }
  });

  Future<void> _remove(XFile? photo) async {
    if (photo == null || kIsWeb) return;
    try {
      await File(photo.path).delete();
    } on FileSystemException {
      // The camera's cache may have already been removed by the system.
    }
  }

  @override
  void dispose() {
    _resolveSend(null);
    _feedback?.cancel();
    _expiry?.cancel();
    _speechRetry?.cancel();
    _listenSession++;
    _releaseHold(cancel: true);
    widget.controls?.detach();
    _asr.stop().catchError((_) {});
    _tts.stop().catchError((_) {});
    WidgetsBinding.instance.removeObserver(this);
    _foreground = false;
    _focusTimer?.cancel();
    _shutterTimer?.cancel();
    _clearGuideWatchdog();
    unawaited(
      _operations.whenComplete(() async {
        await _release();
        await _analysis;
        if (!kIsWeb) await _faceFraming.close();
        await _remove(_capture);
        if (_capture?.path != _thumbnail?.path) await _remove(_thumbnail);
      }),
    );
    _strength.dispose();
    _filterSample.dispose();
    _beautyFrames.dispose();
    _feedbackPosition.dispose();
    _subjectBounds.dispose();
    _zoomDisplay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _capture;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: _surface,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Theme(
        data: ThemeData(
          brightness: Brightness.dark,
          iconTheme: const IconThemeData(color: Color(0xFFECE9EB), size: 24),
          fontFamily: 'PreviewChinese',
          colorSchemeSeed: photoAccent,
        ),
        child: PopScope(
          canPop: photo == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && photo != null) unawaited(_retake());
          },
          child: Scaffold(
            backgroundColor: _surface,
            body: SafeArea(
              child: Column(
                children: [
                  _header(photo != null),
                  Expanded(
                    child: photo == null ? _viewfinder() : _review(photo),
                  ),
                  if (photo == null && _professionalMode)
                    CameraParameterStrip(
                      iso: _iso,
                      timeNs: _timeNs,
                      ev: _ev,
                      wb: _whiteBalance,
                      focus: _manualFocus,
                      enabled: !_busy,
                      selected: _panel == _CameraPanel.professional
                          ? _proParameter
                          : null,
                      onTap: (parameter) {
                        setState(() => _proParameter = parameter);
                        if (_panel != _CameraPanel.professional) {
                          _togglePanel(_CameraPanel.professional);
                        }
                      },
                    ),
                  if (photo == null && _voiceTools) _voiceToolbar(),
                  if (photo == null && !_voiceTools)
                    CameraModeSelector(
                      landscape: _landscape,
                      onSubject: _setSubject,
                      professional: _professionalMode,
                      manual: _iso != null,
                      enabled: !_busy,
                      onChanged: (value) => setState(() {
                        if (_voiceListening) {
                          _interruptVoice();
                          _invalidateAdvice();
                        }
                        if (_filterPanel && !kIsWeb) {
                          unawaited(
                            _enqueue(
                              _guidance && !_guidanceFailed
                                  ? _startGuide
                                  : _syncPreviewStream,
                            ),
                          );
                        }
                        _professionalMode = value;
                        _zoomExpanded = false;
                        _panel = null;
                        _originalPreview = false;
                        _focusMarker = null;
                      }),
                    ),
                  if (photo == null && !_voiceTools) _shootingTools(),
                  if (photo != null) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (final beauty in [true, false])
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() => _reviewBeauty = beauty),
                            style: TextButton.styleFrom(
                              foregroundColor: _reviewBeauty == beauty
                                  ? _accent
                                  : Colors.white70,
                            ),
                            child: Text(beauty ? '美颜' : '滤镜'),
                          ),
                        _compareButton(),
                      ],
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * .36,
                      ),
                      child: SingleChildScrollView(
                        child: _reviewBeauty
                            ? _beautyOptions()
                            : _filterOptions(),
                      ),
                    ),
                  ],
                  photo == null ? _cameraControls() : _reviewControls(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(bool reviewing) => SizedBox(
    height: 52,
    child: reviewing
        ? Stack(
            alignment: Alignment.center,
            children: [
              const Center(
                child: Text(
                  '照片预览',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              Positioned(
                left: 3,
                child: IconButton(
                  onPressed: _busy ? null : _retake,
                  tooltip: '重拍',
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
            ],
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              IconButton(
                onPressed: _busy ? null : () => Navigator.maybePop(context),
                tooltip: '返回首页',
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              PopupMenuButton<FlashMode>(
                enabled: !_busy && _cameraAvailable && !_guide.selfie,
                tooltip: '闪光灯',
                icon: Icon(
                  _flash == FlashMode.off
                      ? Icons.flash_off_rounded
                      : _flash == FlashMode.auto
                      ? Icons.flash_auto_rounded
                      : _flash == FlashMode.torch
                      ? Icons.highlight_outlined
                      : Icons.flash_on_rounded,
                  color: _flash == FlashMode.off ? null : _accent,
                ),
                initialValue: _flash,
                onSelected: (value) =>
                    _submitControl(CameraControlRequest(flash: value.name)),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: FlashMode.off, child: Text('关闭')),
                  PopupMenuItem(value: FlashMode.auto, child: Text('自动闪光')),
                  PopupMenuItem(value: FlashMode.always, child: Text('强制闪光')),
                  PopupMenuItem(value: FlashMode.torch, child: Text('常亮补光')),
                ],
              ),
              TextButton(
                onPressed: _busy ? null : _changeAspect,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: Text(_aspect.label),
              ),
              IconButton(
                onPressed: () => setState(() => _grid = !_grid),
                tooltip: '网格线',
                icon: Icon(
                  Icons.grid_3x3_rounded,
                  color: _grid ? _accent : Colors.white,
                ),
              ),
              IconButton(
                onPressed: _busy ? null : () => _togglePanel(_CameraPanel.more),
                tooltip: '更多设置',
                icon: Icon(
                  Icons.more_horiz_rounded,
                  color: _panel == _CameraPanel.more ? _accent : null,
                ),
              ),
            ],
          ),
  );

  Widget _viewfinder() {
    final camera = _camera;
    if (!_cameraAvailable) {
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: _error == null
              ? const CircularProgressIndicator(color: _accent)
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.no_photography_outlined, size: 38),
                      const SizedBox(height: 16),
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : () => _perform(() => _open(_direction)),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, limits) {
        final ratio = _aspect.portraitRatio;
        final width = math.min(limits.maxWidth, limits.maxHeight * ratio);
        final height = width / ratio;
        _viewport = Size(width, height);
        _feedbackHeight = limits.maxHeight - 16;
        final source = camera?.value.previewSize ?? const Size(640, 480);
        final portrait = source.width > source.height ? source.flipped : source;
        final panel = _activePanel();
        return ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: SizedBox.fromSize(
                  size: _viewport,
                  child: ClipRect(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        GestureDetector(
                          key: const ValueKey('camera-gestures'),
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (event) => _focusAt(
                            event.localPosition,
                            Size(width, height),
                            portrait,
                          ),
                          onScaleStart: _gestureStart,
                          onScaleUpdate: _gestureUpdate,
                          onScaleEnd: (_) => _hideFocusLater(),
                          onLongPressStart: (event) async {
                            await _focusAt(
                              event.localPosition,
                              Size(width, height),
                              portrait,
                            );
                            await _toggleFocusLock();
                            if (mounted) _hideFocusLater();
                          },
                          child: _filtered(
                            FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox.fromSize(
                                size: portrait,
                                child: camera == null
                                    ? _webCameraPreview()
                                    : Transform(
                                        alignment: Alignment.center,
                                        transform: Matrix4.diagonal3Values(
                                          _guide.selfie && !_mirrorSelfie
                                              ? -1
                                              : 1,
                                          1,
                                          1,
                                        ),
                                        child: CameraPreview(camera),
                                      ),
                              ),
                            ),
                          ),
                        ),
                        if (_grid)
                          const IgnorePointer(
                            child: CustomPaint(painter: _ThirdsGrid()),
                          ),
                        if (_guidance &&
                            !_guidanceFailed &&
                            !_landscape &&
                            _pose != null)
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _Corners(
                                _pose?.needsLegs == true
                                    ? const Rect.fromLTRB(.18, .13, .82, .88)
                                    : _guide.outline,
                                _cue == Cue.ready,
                              ),
                            ),
                          ),
                        if (_guidance &&
                            (!_guidanceFailed || _showFeedback) &&
                            (!_landscape || _showFeedback) &&
                            _focusMarker == null &&
                            panel == null &&
                            _countdown == 0 &&
                            !_readingScene &&
                            !_voiceListening &&
                            _pendingWords == null)
                          ValueListenableBuilder<Rect?>(
                            valueListenable: _subjectBounds,
                            builder: (_, bounds, _) =>
                                _movementHint(bounds, width, height),
                          ),
                        if (_focusMarker case final marker?)
                          Positioned(
                            left: (marker.dx - 32)
                                .clamp(4, math.max(4, width - 68))
                                .toDouble(),
                            top: (marker.dy - 32)
                                .clamp(4, math.max(4, height - 68))
                                .toDouble(),
                            child: CameraFocusFeedback(
                              key: ValueKey(marker),
                              locked: _focusLocked,
                            ),
                          ),
                        if ((_focusMarker != null ||
                                _ev.abs() > .01 ||
                                _iso != null) &&
                            panel == null)
                          Positioned(
                            left: 10,
                            top: ((_focusMarker?.dy ?? height / 2) - 122)
                                .clamp(60, math.max(60, height - 250))
                                .toDouble(),
                            child: CameraExposureRail(
                              ev: _ev,
                              min: _minEv,
                              max: _maxEv,
                              manual: _iso != null,
                              onChanged: _busy ? null : _setExposure,
                              onReset: () => _iso != null
                                  ? _submitControl(
                                      const CameraControlRequest(
                                        autoExposure: true,
                                        ev: 0,
                                      ),
                                    )
                                  : _setExposure(0),
                            ),
                          ),
                        IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: _shutterPulse ? .75 : 0,
                            duration: const Duration(milliseconds: 90),
                            child: const ColoredBox(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_guidance &&
                  !_filterPanel &&
                  _suggestion == null &&
                  !_readingScene &&
                  (!_showFeedback || movementFromNote(_voiceStatus) == null))
                Positioned(
                  top: 13,
                  left: 10,
                  right: 10,
                  child: Center(
                    child: _guidanceFailed
                        ? FilledButton.tonalIcon(
                            onPressed: _busy ? null : _retryGuide,
                            icon: const Icon(Icons.refresh),
                            label: const Text('重试智能引导'),
                          )
                        : _pill(
                            icon: _landscape
                                ? Icons.landscape_outlined
                                : _cueIcon(_cue),
                            text: _liveTip,
                          ),
                  ),
                ),
              if (_countdown > 0)
                IgnorePointer(
                  child: Center(
                    child: Text(
                      '$_countdown',
                      style: const TextStyle(
                        fontSize: 72,
                        fontWeight: FontWeight.w700,
                        shadows: [Shadow(blurRadius: 14)],
                      ),
                    ),
                  ),
                ),
              if (panel == null && !_showFeedback)
                Positioned(
                  right: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(child: _zoomChips()),
                ),
              if (_showFeedback)
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: ValueListenableBuilder<double>(
                      valueListenable: _feedbackPosition,
                      builder: (_, position, child) => Align(
                        alignment: Alignment(0, position),
                        child: child,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.min(420, limits.maxWidth * .91),
                          maxHeight: math.max(0.0, limits.maxHeight - 16) * .85,
                        ),
                        child: _voiceFeedback(),
                      ),
                    ),
                  ),
                )
              else
                Positioned(
                  left: 7,
                  right: 7,
                  bottom: 7,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight:
                          limits.maxHeight *
                          (_panel == _CameraPanel.more ? .95 : .80),
                    ),
                    child: SingleChildScrollView(
                      reverse: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (panel == null && _pose != null) _poseReference(),
                          if (_panel == _CameraPanel.beauty ||
                              _panel == _CameraPanel.filters)
                            Align(
                              alignment: Alignment.centerRight,
                              child: _compareButton(),
                            ),

                          if (panel != null) ...[
                            if (_panel != _CameraPanel.more)
                              Align(
                                alignment: Alignment.centerRight,
                                child: IconButton(
                                  tooltip: '收起面板',
                                  onPressed: () => _togglePanel(_panel!),
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.black54,
                                  ),
                                  icon: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                  ),
                                ),
                              ),
                            panel,
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _poseReference() => Align(
    alignment: Alignment.centerLeft,
    child: Material(
      borderRadius: BorderRadius.circular(8),
      color: Colors.black54,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _selectPose,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 28, height: 42, child: PosePhoto(_pose!)),
              IconButton(
                tooltip: '对照样图引导',
                icon: const Icon(Icons.auto_awesome, color: _accent),
                onPressed: !_aiReady || _pendingWords != null
                    ? null
                    : () => _analyseScene(
                        question: _landscape
                            ? '请对照参考图，指导我调整风景构图。'
                            : '请对照参考图，指导我调整动作和构图。',
                      ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 176),
                  child: Text(
                    _pose!.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _compareButton() => Listener(
    onPointerDown: (_) => setState(() => _originalPreview = true),
    onPointerUp: (_) => setState(() => _originalPreview = false),
    onPointerCancel: (_) => setState(() => _originalPreview = false),
    child: Semantics(
      button: true,
      label: '按住看原图',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _originalPreview ? const Color(0xFF393338) : Colors.black54,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white24),
        ),
        child: Text(
          _originalPreview ? '原图 · 松开恢复' : '按住看原图',
          style: const TextStyle(fontSize: 12),
        ),
      ),
    ),
  );

  Widget _zoomChips() => ValueListenableBuilder<double>(
    valueListenable: _zoomDisplay,
    builder: (context, value, _) => CameraZoomControl(
      value: value,
      min: _minimumZoom,
      max: _maximumZoom,
      expanded: _zoomExpanded,
      enabled: !_busy,
      onToggle: () => setState(() => _zoomExpanded = !_zoomExpanded),
      onChanged: _manualZoom,
    ),
  );

  Widget? _activePanel() => switch (_panel) {
    _CameraPanel.professional => CameraProPanel(
      capabilities: _proCapabilities,
      parameter: _proParameter,
      ev: _ev,
      minEv: _minEv,
      maxEv: _maxEv,
      onExposure: _setExposure,
      iso: _iso,
      timeNs: _timeNs,
      wb: _whiteBalance,
      focus: _manualFocus,
      busy: _busy,
      onRequest: _submitControl,
    ),
    _CameraPanel.filters => _filterOptions(),
    _CameraPanel.beauty => _beautyOptions(),
    _CameraPanel.more => _advancedSettings(),
    _CameraPanel.voice || null => null,
  };

  void _speakCurrentCue() {
    if (!mounted ||
        !_foreground ||
        !_guidance ||
        !_spokenGuidance ||
        _guidanceFailed ||
        _capture != null ||
        _cue != _candidate ||
        _lastSpoken == _liveTip) {
      return;
    }
    final now = _clock.elapsedMilliseconds;
    if (_voiceListening ||
        _busy ||
        _readingScene ||
        _suggestion != null ||
        _speaking ||
        now < _pauseUntil ||
        now - _lastSpokenAt < 3000) {
      _speechRetry = Timer(const Duration(milliseconds: 500), _speakCurrentCue);
      return;
    }
    unawaited(_speakGuidance(_liveTip));
  }

  Future<void> _speakGuidance(String text, {bool reply = false}) async {
    final now = _clock.elapsedMilliseconds;
    if (!_spokenGuidance ||
        _inVoiceSettings ||
        _voiceListening ||
        (_speaking && !reply) ||
        !_foreground ||
        _capture != null ||
        (!reply && (text == _lastSpoken || now - _lastSpokenAt < 3000))) {
      return;
    }
    final session = ++_speechSession;
    _speaking = true;
    _lastSpoken = text;
    _lastSpokenAt = now;
    try {
      if (reply) await _tts.stop().catchError((_) {});
      if (session != _speechSession) return;
      if (!mounted ||
          !_foreground ||
          _voiceListening ||
          !_spokenGuidance ||
          _capture != null) {
        return;
      }
      await _tts.speak(text);
    } on PlatformException catch (error) {
      if (session == _speechSession &&
          error.code != 'tts_cancelled' &&
          mounted) {
        setState(() => _spokenGuidance = false);
        _show('系统中文朗读不可用，已暂停语音引导');
      }
    } catch (_) {
      if (mounted && session == _speechSession) {
        setState(() => _spokenGuidance = false);
        _show('系统朗读暂不可用');
      }
    } finally {
      if (session == _speechSession) _speaking = false;
    }
  }

  void _releaseHold({bool cancel = false}) {
    final hold = _hold;
    if (hold == null) return;
    _hold = null;
    hold.complete();
    if (cancel) return;
    if (_asrStarted) {
      setState(() => _voiceStatus = '正在识别…');
      unawaited(_asr.endSpeech().catchError((_) {}));
    }
  }

  Future<void> _listenVoice({bool held = false}) async {
    if (!_aiReady ||
        _pendingWords != null ||
        _busy ||
        _inVoiceSettings ||
        _voiceListening ||
        _capture != null ||
        _readingScene ||
        !_foreground) {
      return;
    }
    if (kIsWeb || Platform.isIOS) {
      await _typeQuestion();
      return;
    }
    _speechSession++;
    _speaking = false;
    final hold = _hold = held ? Completer<void>() : null;
    final sourcePanel = _panel;
    final session = ++_listenSession;
    final revision = _revision;
    bool current() =>
        mounted &&
        _foreground &&
        _capture == null &&
        _listenSession == session &&
        _panel == sourcePanel;
    setState(() {
      _feedback?.cancel();
      _zoomExpanded = false;
      _voiceListening = true;
      _asrStarted = false;
      _voiceStatus = '正在启动识别…';
      _recognized = null;
    });
    try {
      await _tts.stop().catchError((_) {});
      if (!current()) return;
      if (hold?.isCompleted == true) {
        _reply('请按住直到开始收音');
        return;
      }

      _asrStarted = true;
      final text = await _asr.listenLocal(
        held: held,
        onReady: () {
          if (current() && hold?.isCompleted != true) {
            setState(() => _voiceStatus = '可以说话了');
          }
        },
      );
      if (!current()) return;
      _asrStarted = false;
      // 部分系统会自动断句。提前返回的结果也要等用户松手再执行。
      if (hold != null && !hold.isCompleted) {
        setState(() => _voiceStatus = '识别完成，松开核对');
        await hold.future;
      }
      if (!current()) return;
      setState(() => _voiceListening = false);
      if (text.trim().isEmpty) {
        _reply('没有听清，请再说一次');
        return;
      }
      if (revision != _revision) {
        _reply('相机状态已变化，请重新说一次');
        return;
      }
      setState(() => _pendingWords = text.trim());
    } catch (error) {
      if (current()) {
        _briefFeedback();
        setState(
          () => _voiceStatus = error is PlatformException
              ? error.message ?? '没有听清，请重试'
              : '识别不可用，请重试或用文字输入',
        );
      }
    } finally {
      if (mounted && session == _listenSession) {
        _asrStarted = false;
        _releaseHold(cancel: true);
        setState(() => _voiceListening = false);
      }
    }
  }

  Future<void> _typeQuestion() async {
    final sourcePanel = _panel;
    var value = '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('问拍照助手'),
        content: TextField(
          autofocus: true,
          maxLength: 160,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(hintText: '例如：逆光拍人像怎么调？'),
          onChanged: (v) => value = v,
          onSubmitted: (v) => Navigator.pop(dialog, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, value),
            child: const Text('发送指令'),
          ),
        ],
      ),
    );
    if (result != null && mounted && _foreground && _panel == sourcePanel) {
      await _handleCommand(result);
    }
  }

  // 样式和画幅不涉及硬件，仍只匹配用户明确说出的完整指令。
  bool _applyStyleCommand(String text) {
    final value = text
        .replaceAll(RegExp(r'[\s，。！？、]'), '')
        .replaceFirst(RegExp(r'^(请)?(帮我)?(把)?'), '');
    if (const [
      '拍风景',
      '拍景',
      '切换到风景',
      '风景模式',
      '切换到风景模', // 轻量离线模型偶尔漏掉末尾的“式”。
      '切换到风景模式',
      '拍人',
      '拍人像',
      '人像模式',
      '切换到人像',
      '切换到人像模式',
    ].contains(value)) {
      _setSubject(value.contains('景'));
      _reply(_landscape ? '已切换到风景模式' : '已切换到人像模式');
      return true;
    }
    final pose = PosePreset.all
        .where(
          (p) => [
            p.title,
            if (p == PosePreset.walking) '慢步向前',
            if (p == PosePreset.shoulder) '侧身回眸',
            if (p == PosePreset.seated) '轻靠坐姿',
            '选择${p.title}',
            '切换到${p.title}',
          ].contains(value),
        )
        .firstOrNull;
    if (pose != null || value == '取消姿势引导') {
      if (pose != null) _setSubject(pose.landscape);
      _pose = pose;
      _resetGuide();
      _reply(pose?.action ?? '已取消姿势引导');
      return true;
    }
    final style = PhotoFilter.values
        .where(
          (f) => [
            '${f.label}滤镜',
            '切换到${f.label}滤镜',
            '滤镜调成${f.label}',
          ].contains(value),
        )
        .firstOrNull;
    if (style != null || value == '关闭滤镜') {
      _invalidateAdvice();
      _selectFilter(style ?? PhotoFilter.original);
      _reply('已切换到${_filter.label}');
      return true;
    }
    if (value == '一键自然' || value == '自然美颜' || value == '开启美颜') {
      _invalidateAdvice();
      _setBeauty(naturalBeauty, replace: true);
      _reply('已应用自然美颜');
      return true;
    }
    if (value == '关闭美颜' || value == '重置美颜') {
      _invalidateAdvice();
      _setBeauty({}, replace: true);
      _reply('已关闭美颜');
      return true;
    }
    final beauty = RegExp(
      r'^(磨皮|提亮|红润)(?:调到|调成|设为|设置为)?(?:百分之)?(\d{1,3})%?$',
    ).firstMatch(value);
    if (beauty != null) {
      final level = double.parse(beauty[2]!);
      if (level > 100) {
        _reply('美颜强度范围是 0 到 100');
        return true;
      }
      _invalidateAdvice();
      _setBeauty({beauty[1]!: level});
      _reply('已设置${beauty[1]} ${level.round()}');
      return true;
    }
    final aspect = PhotoAspect.values
        .where(
          (a) => [
            '画幅${a.label}',
            '画幅调到${a.label}',
            '画幅${a.label.replaceAll(":", "比")}',
          ].contains(value),
        )
        .firstOrNull;
    if (aspect != null) {
      _aspect = aspect;
      _resetGuide();
      _reply('画幅已切换到${aspect.label}');
      return true;
    }
    return false;
  }

  Future<void> _handleCommand(String input, {String? confirmed}) async {
    if (_busy ||
        _capture != null ||
        !_foreground ||
        _readingScene ||
        _voiceListening) {
      return;
    }
    final text = String.fromCharCodes(input.trim().runes.take(160));
    if (text.isEmpty) return;
    setState(() => _recognized = text);
    try {
      final command = parseVoiceCameraCommand(text, zoom: _zoom, ev: _ev);
      if (command == null) {
        if (_applyStyleCommand(text)) return;
        if (RegExp('^(不要|别|不用|取消|停止|不想)').hasMatch(text)) {
          _invalidateAdvice();
          _reply('好的，保持当前设置');
          return;
        }
        await _analyseScene(question: text, confirmed: confirmed);
        return;
      }
      switch (command.action) {
        case VoiceCameraAction.apply:
          await _acceptAdvice();
        case VoiceCameraAction.decline:
          _invalidateAdvice();
          _reply('已取消建议，保持当前设置');
        case VoiceCameraAction.local:
          _localAdvice(text);
        case VoiceCameraAction.status:
          _reply(
            '${_guide.selfie ? "前置" : "后置"}，${_zoom.toStringAsFixed(1)} 倍，${_iso == null ? "自动曝光，EV ${_ev.toStringAsFixed(2)}" : "ISO $_iso，快门 ${_timeNs! / 1e6} 毫秒"}，闪光${flashNames[_flash.name]}',
          );
        case VoiceCameraAction.guidance:
          if (!_guidance) await _toggleGuide();
          if (!mounted) return;
          setState(() => _spokenGuidance = true);
          _reply(_liveTip);
        case VoiceCameraAction.silence:
          setState(() {
            _spokenGuidance = false;
            _briefFeedback();
            _voiceStatus = '已关闭语音引导';
          });
          await _tts.stop().catchError((_) {});
        case VoiceCameraAction.timer3 ||
            VoiceCameraAction.timer10 ||
            VoiceCameraAction.timerOff:
          _delay = command.action == VoiceCameraAction.timer3
              ? 3
              : command.action == VoiceCameraAction.timer10
              ? 10
              : 0;
          _reply(_delay == 0 ? '已关闭倒计时' : '已设置 $_delay 秒倒计时');
        case VoiceCameraAction.lock:
          if (!_focusLocked) await _toggleFocusLock();
          _reply(_focusLocked ? '已锁定对焦' : '未能锁定对焦');
        case VoiceCameraAction.capture:
          await _takePhoto();
        case VoiceCameraAction.switchLens ||
            VoiceCameraAction.front ||
            VoiceCameraAction.rear:
          final wantFront = command.action == VoiceCameraAction.switchLens
              ? !_guide.selfie
              : command.action == VoiceCameraAction.front;
          if (wantFront != _guide.selfie) await _switch();
          _reply(
            _guide.selfie == wantFront
                ? (wantFront ? '当前为前置镜头' : '当前为后置镜头')
                : '没有可用的目标镜头',
          );
        case VoiceCameraAction.beauty:
          if (!_photoBeauty.enabled) _setBeauty(naturalBeauty);
          await _togglePanel(_CameraPanel.beauty);
        case VoiceCameraAction.filters:
          await _togglePanel(_CameraPanel.filters);
        case VoiceCameraAction.pose:
          await _selectPose();
        case VoiceCameraAction.scene:
          await _analyseScene(question: text, confirmed: confirmed);
        case VoiceCameraAction.control:
          final r = command.request!;
          await _applyControlRequest(r);
          final actual = r.ev == null
              ? describeControls(r)
              : describeControls(
                  CameraControlRequest(ev: _ev, autoExposure: r.autoExposure),
                );
          _reply('${kIsWeb ? "样片演示" : "已设置"} · $actual');
      }
    } catch (error) {
      _reply(switch (error) {
        ArgumentError() => error.message.toString(),
        StateError() => error.message,
        UnsupportedError() => error.message ?? '当前镜头不支持该操作',
        _ => '相机未接受设置，请检查参数后重试',
      });
    }
  }

  Widget _panelTitle(String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 11, color: Colors.white54),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: '关闭设置',
          onPressed: () {
            if (_voiceListening) _interruptVoice();
            setState(() => _panel = null);
          },
          icon: const Icon(Icons.close_rounded, size: 20),
        ),
      ],
    ),
  );

  Widget _settingRow(
    String title,
    IconData icon,
    Widget control, {
    String? detail,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, size: 19, color: Colors.white60),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 13)),
              if (detail != null)
                Text(
                  detail,
                  style: const TextStyle(fontSize: 10, color: Colors.white54),
                ),
            ],
          ),
        ),
        control,
      ],
    ),
  );

  // 正文独立滚动，确认操作始终位于卡片底部，长文本不挤占按钮。
  Widget _feedbackCard(Widget body, List<Widget> actions, {Widget? close}) =>
      Builder(
        builder: (cardContext) => Material(
          color: const Color(0xfcfff6f4),
          elevation: 3,
          shadowColor: const Color(0x66431f33),
          textStyle: Theme.of(
            cardContext,
          ).textTheme.bodyMedium!.copyWith(color: photoInk, fontSize: 15),
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 仅顶部握柄拖动浮窗，正文滑动只翻阅长消息。
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                key: const ValueKey('feedback-grip'),
                onVerticalDragUpdate: (event) {
                  final room =
                      (_feedbackHeight - (cardContext.size?.height ?? 0));
                  if (room > 0) {
                    _feedbackPosition.value =
                        (_feedbackPosition.value + event.delta.dy * 2 / room)
                            .clamp(-1.0, 1.0);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        color: photoRose,
                        size: 21,
                      ),
                      const SizedBox(width: 7),
                      const Expanded(
                        child: Text(
                          '樱咔助手',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: photoRose,
                          ),
                        ),
                      ),
                      if (close != null) close else const SizedBox(height: 40),
                    ],
                  ),
                ),
              ),
              Flexible(
                child: Scrollbar(
                  child: SingleChildScrollView(
                    key: ValueKey(_pendingWords ?? _voiceStatus),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: body,
                  ),
                ),
              ),
              if (actions.isNotEmpty)
                const Divider(height: 1, color: Color(0x30a34b6c)),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    children: actions,
                  ),
                ),
            ],
          ),
        ),
      );

  Widget _voiceFeedback() {
    final words = _pendingWords;
    if (words != null || _sendChoice != null) {
      final reference = _pose != null;
      void accept(String? choice) {
        setState(() => _pendingWords = null);
        if (words == null) {
          _resolveSend(choice);
          return;
        }
        if (choice == null) return;
        if (choice == 'scene' || choice == 'reference') {
          unawaited(_analyseScene(question: words, confirmed: choice));
        } else {
          unawaited(_handleCommand(words, confirmed: choice));
        }
      }

      return _feedbackCard(
        Text(
          [
            if (words != null) words else '发送给 AI？',
            if (reference) '参考图 · ${_pose!.title}',
          ].join('\n'),
          style: const TextStyle(fontSize: 15, height: 1.45),
        ),
        [
          for (final item in [
            ('text', words == null || reference ? '仅文字' : '确定'),
            if (reference) ('reference', '附样图'),
            ('scene', reference ? '画面+样图' : '发送画面'),
            (null, '取消'),
          ])
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: item.$1 == null ? Colors.black54 : photoRose,
              ),
              onPressed: _busy ? null : () => accept(item.$1),
              child: Text(item.$2),
            ),
        ],
      );
    }

    final pending = _suggestion != null && !_voiceListening;
    if (_voiceListening) {
      return Material(
        color: const Color(0xe6432739),
        shape: const StadiumBorder(side: BorderSide(color: Colors.white38)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 16),
            const Icon(Icons.graphic_eq_rounded, color: photoAccent),
            const SizedBox(width: 8),
            Flexible(child: Text(_voiceStatus)),
            IconButton(
              tooltip: '关闭提示',
              onPressed: () => setState(_interruptVoice),
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      );
    }
    return _feedbackCard(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!pending && _recognized != null)
            Text(
              '识别：$_recognized',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          Text(
            pending ? _suggestion!.note : _voiceStatus,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              height: 1.45,
              color: photoInk,
            ),
          ),
          if (pending)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _suggestion!.summary,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: photoRose,
                ),
              ),
            ),
        ],
      ),
      [
        if (pending)
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: photoRose,
              foregroundColor: photoPaper,
            ),
            onPressed: _busy ? null : _acceptAdvice,
            child: const Text('应用建议'),
          ),
      ],
      close: IconButton(
        color: photoRose,
        tooltip: pending ? '忽略' : '关闭提示',
        onPressed: () => setState(() {
          if (_readingScene) _sceneDismissed = true;
          if (pending || _readingScene) _invalidateAdvice();
          _feedback?.cancel();
        }),
        icon: const Icon(Icons.close_rounded, size: 20),
      ),
    );
  }

  Future<void> _openVoiceSettings() async {
    if (_inVoiceSettings) return;
    _inVoiceSettings = true;
    _invalidateAdvice();
    _speechSession++;
    _speaking = false;
    await _tts.stop().catchError((_) {});
    try {
      if (mounted) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const VoiceSettingsPage()),
        );
      }
    } finally {
      _inVoiceSettings = false;
    }
  }

  Widget _mic({bool expanded = false}) {
    final typed = kIsWeb || Platform.isIOS;
    final label = _hold != null
        ? '松开识别'
        : _voiceListening
        ? '停止'
        : expanded
        ? '语音助手'
        : '语音';
    final disabled =
        !_aiReady || _pendingWords != null || _busy || _readingScene;
    return GestureDetector(
      onLongPressStart: disabled || typed
          ? null
          : (_) => _listenVoice(held: true),
      onLongPressEnd: (_) => _releaseHold(),
      onLongPressCancel: () {
        if (_hold != null) setState(_interruptVoice);
      },
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: Size.zero,
          padding: EdgeInsets.zero,
          foregroundColor: _voiceListening ? _accent : Colors.white,
        ),
        onPressed: disabled
            ? null
            : _voiceListening
            ? _asr.endSpeech
            : _listenVoice,
        child: Flex(
          direction: expanded ? Axis.horizontal : Axis.vertical,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _voiceListening
                  ? Icons.graphic_eq_rounded
                  : Icons.mic_none_rounded,
              size: expanded ? 21 : 25,
              color: expanded ? _accent : null,
            ),
            const SizedBox(width: 5, height: 4),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(fontSize: expanded ? 14 : 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _setSpokenGuidance(bool value) {
    setState(() => _spokenGuidance = value);
    if (value) {
      _lastSpoken = null;
      unawaited(
        _speakGuidance(
          _suggestion == null ? _liveTip : _voiceStatus,
          reply: true,
        ),
      );
    } else {
      unawaited(_tts.stop().catchError((_) {}));
    }
  }

  Future<void> _chooseLocalScene() async {
    final shot = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: photoPaper,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '按拍摄需求调参',
                style: TextStyle(
                  color: photoInk,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final intent in [
                    '当前构图',
                    if (_landscape) ...[
                      '日落剪影',
                      '海边蓝天',
                      '阴天森林',
                      '远山',
                      '三脚架夜景星空',
                    ] else ...[
                      '半身人像',
                      '全身人像',
                      '逆光人像',
                      '运动抓拍',
                      '夜景人像',
                    ],
                    '霓虹夜景',
                  ])
                    ActionChip(
                      backgroundColor: Colors.white,
                      label: Text(
                        intent,
                        style: const TextStyle(color: photoRose),
                      ),
                      onPressed: () => Navigator.pop(context, intent),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && shot != null && _foreground && !_busy && _capture == null) {
      _localAdvice(shot);
    }
  }

  Widget _voiceToolbar() {
    final disabled =
        _pendingWords != null || _busy || _voiceListening || _readingScene;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 42,
          child: Row(
            children: [
              Expanded(child: _mic(expanded: true)),
              if (!kIsWeb) ...[
                const SizedBox(height: 16, child: VerticalDivider(width: 14)),
                const Icon(Icons.volume_up_outlined, size: 19),
                const SizedBox(width: 5),
                const Text('语音引导', style: TextStyle(fontSize: 13)),
                Transform.scale(
                  scale: .78,
                  child: Switch(
                    value: _spokenGuidance,
                    activeTrackColor: _accent,
                    onChanged: _setSpokenGuidance,
                  ),
                ),
              ],
              IconButton(
                tooltip: '收起语音工具',
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () => _togglePanel(_CameraPanel.voice),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 64,
          child: Row(
            children: [
              Expanded(
                child: _toolButton(
                  '打字',
                  Icons.keyboard_outlined,
                  disabled ? null : _typeQuestion,
                  active: false,
                ),
              ),
              Expanded(
                child: _toolButton(
                  '参考图',
                  Icons.add_photo_alternate_outlined,
                  disabled ? null : _pickReference,
                  active: _pose != null,
                ),
              ),
              Expanded(
                child: _toolButton(
                  '本地调参',
                  Icons.tune_rounded,
                  disabled ? null : _chooseLocalScene,
                  active: false,
                ),
              ),
              Expanded(
                child: _toolButton(
                  _readingScene ? '分析中' : '场景 AI',
                  Icons.auto_awesome_outlined,
                  disabled ? null : _analyseScene,
                  active: _readingScene,
                ),
              ),
              Expanded(
                child: _toolButton(
                  '语音设置',
                  Icons.settings_outlined,
                  disabled ? null : _openVoiceSettings,
                  active: true,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _advancedSettings() => CameraPanelSurface(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panelTitle('拍摄设置', '构图、自拍与相机偏好'),
        Row(
          children: [
            for (final item in [
              (
                '网格线',
                Icons.grid_3x3_rounded,
                _grid,
                () => setState(() => _grid = !_grid),
              ),
              (
                _delay == 0 ? '倒计时' : '$_delay 秒',
                Icons.timer_outlined,
                _delay != 0,
                () => setState(
                  () => _delay = _delay == 0
                      ? 3
                      : _delay == 3
                      ? 10
                      : 0,
                ),
              ),
              (_aspect.label, Icons.aspect_ratio_rounded, true, _changeAspect),
            ])
              Expanded(
                child: CameraPanelTab(
                  label: item.$1,
                  icon: item.$2,
                  active: item.$3,
                  onTap: _busy ? null : item.$4,
                ),
              ),
          ],
        ),
        const Divider(color: Colors.white12, height: 24),
        _settingRow(
          '当前镜头',
          Icons.cameraswitch_outlined,
          TextButton(
            onPressed: _busy ? null : _switch,
            child: Text(_guide.selfie ? '前置 · 切换' : '后置 · 切换'),
          ),
        ),
        _settingRow(
          '自拍镜像',
          Icons.flip_rounded,
          Switch(
            value: _mirrorSelfie,
            onChanged: (value) => setState(() {
              _mirrorSelfie = value;
              _resetGuide();
            }),
          ),
          detail: '前置取景与保存保持一致',
        ),
        _settingRow(
          '对焦锁定',
          Icons.center_focus_strong_rounded,
          Switch(
            value: _focusLocked,
            onChanged: _busy || !_cameraAvailable
                ? null
                : (_) => _toggleFocusLock(),
          ),
        ),
        _settingRow(
          '智能引导',
          Icons.auto_awesome_outlined,
          Switch(
            value: _guidance,
            onChanged: _busy || !_cameraAvailable
                ? null
                : (_) => _toggleGuide(),
          ),
        ),
        const Divider(color: Colors.white12, height: 16),
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: _busy
                    ? null
                    : () => _togglePanel(_CameraPanel.professional),
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text('专业参数'),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      backgroundColor: photoPaper,
                      appBar: AppBar(title: const Text('设置')),
                      body: const SettingsPage(),
                    ),
                  ),
                ),
                icon: const Icon(Icons.settings_outlined, size: 17),
                label: const Text('全部设置'),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _movementHint(Rect? bounds, double width, double height) {
    final direction = _showFeedback
        ? movementFromNote(_suggestion?.note ?? _voiceStatus)
        : _cue;
    if (direction == null || (!_showFeedback && bounds == null)) {
      return const SizedBox.shrink();
    }
    final icon = switch (direction) {
      Cue.left => Icons.arrow_back_rounded,
      Cue.right => Icons.arrow_forward_rounded,
      Cue.up || Cue.showHead => Icons.arrow_upward_rounded,
      Cue.down => Icons.arrow_downward_rounded,
      Cue.closer => Icons.zoom_in_rounded,
      Cue.farther || Cue.showFeet => Icons.zoom_out_rounded,
      _ => null,
    };
    if (icon == null || width < 160 || height < 150) {
      return const SizedBox.shrink();
    }
    final center = bounds?.center ?? const Offset(.5, .38);
    final target = switch (direction) {
      Cue.showHead => Offset(center.dx, bounds?.top ?? .15),
      Cue.showFeet => Offset(center.dx, bounds?.bottom ?? .85),
      Cue.left || Cue.right || Cue.up || Cue.down => _guide.targetCenter,
      _ => center,
    };
    final zoom = _showFeedback ? null : _suggestedZoom;
    final y =
        switch (direction) {
          Cue.showFeet => bounds?.bottom,
          Cue.showHead => bounds?.top,
          _ => center.dy,
        } ??
        center.dy;
    // 避开主体、右侧倍率控件和左侧测光条，只有倍率按钮接收触摸。
    final x = center.dx < .5
        ? math.max((bounds!.right * width + 12), target.dx * width + 32)
        : math.min(((bounds?.left ?? .5) * width - 84), target.dx * width - 94);
    return Stack(
      children: [
        if (bounds != null &&
            (direction == Cue.closer ||
                direction == Cue.farther ||
                direction == Cue.showFeet))
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _Corners(
                  bounds.intersect(const Rect.fromLTRB(.02, .02, .98, .98)),
                  false,
                ),
              ),
            ),
          ),
        AnimatedPositioned(
          left: (target.dx * width - 27).clamp(4.0, width - 58),
          top: (target.dy * height - 27).clamp(4.0, height - 58),
          duration: const Duration(milliseconds: 200),
          child: const IgnorePointer(child: GuideFocusPulse()),
        ),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          left: x.clamp(
            _ev.abs() > .01 || _iso != null ? 54.0 : 8.0,
            math.max(54.0, width - 128),
          ),
          top: (y * height - 28).clamp(54.0, height - 88),
          child: TweenAnimationBuilder<double>(
            key: ValueKey(direction),
            tween: Tween(begin: .65, end: 1),
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutBack,
            builder: (_, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: IgnorePointer(
              ignoring: zoom == null,
              child: Material(
                color: const Color(0xCC71334F),
                shape: const StadiumBorder(
                  side: BorderSide(color: photoAccent),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: zoom == null ? null : () => _manualZoom(zoom),
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icon,
                          size: 32,
                          color: photoPaper,
                          semanticLabel: direction.label,
                        ),
                        if (zoom != null)
                          Text(
                            '${zoom.toStringAsFixed(2)}×',
                            style: const TextStyle(
                              color: photoPaper,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  IconData _cueIcon(Cue cue) => switch (cue) {
    Cue.left => Icons.arrow_back,
    Cue.right => Icons.arrow_forward,
    Cue.up => Icons.arrow_upward,
    Cue.down => Icons.arrow_downward,
    Cue.closer => Icons.zoom_in,
    Cue.farther => Icons.zoom_out,
    Cue.showFeet => Icons.directions_walk_rounded,
    Cue.side ||
    Cue.turn ||
    Cue.lift ||
    Cue.chin => Icons.accessibility_new_rounded,
    Cue.showHead => Icons.arrow_upward,
    Cue.tooDark || Cue.tooBright => Icons.wb_sunny_outlined,
    Cue.ready => Icons.check_circle_outline,
    Cue.waiting => Icons.face_retouching_natural,
  };

  Widget _shootingTools() => SizedBox(
    height: 64,
    child: Row(
      children: [
        Expanded(
          child: _toolButton(
            '姿势',
            Icons.accessibility_new_rounded,
            _busy ? null : _selectPose,
            active: _pose != null,
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _mic()),
              SizedBox(
                width: 34,
                child: IconButton(
                  tooltip: '展开语音工具',
                  padding: EdgeInsets.zero,
                  alignment: const Alignment(0, -.42),
                  icon: Icon(
                    Icons.keyboard_arrow_up_rounded,
                    color: _aiReady ? _accent : Colors.white24,
                    size: 21,
                  ),
                  onPressed:
                      !_aiReady ||
                          _pendingWords != null ||
                          _busy ||
                          _voiceListening
                      ? null
                      : () => _togglePanel(_CameraPanel.voice),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _toolButton(
            '美颜',
            Icons.face_retouching_natural_outlined,
            _busy ? null : () => _togglePanel(_CameraPanel.beauty),
            active: _panel == _CameraPanel.beauty || _photoBeauty.enabled,
          ),
        ),
        Expanded(
          child: _toolButton(
            '滤镜',
            Icons.tonality_outlined,
            _busy ? null : () => _togglePanel(_CameraPanel.filters),
            active:
                _panel == _CameraPanel.filters ||
                _filter != PhotoFilter.original ||
                _lut != null,
          ),
        ),
      ],
    ),
  );

  Widget _toolButton(
    String title,
    IconData icon,
    VoidCallback? onPress, {
    required bool active,
  }) => TextButton(
    onPressed: onPress,
    style: TextButton.styleFrom(
      foregroundColor: active ? _accent : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      minimumSize: const Size(0, 44),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 25),
        const SizedBox(height: 4),
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    ),
  );

  Widget _pill({required IconData icon, required String text}) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.78),
      borderRadius: BorderRadius.circular(36),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon == Icons.face_retouching_natural)
            Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                color: _accent,
                shape: BoxShape.circle,
              ),
            )
          else
            Icon(icon, size: 18, color: _accent),
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _cameraControls() {
    final canSwitch =
        _cameras?.any(
          (item) =>
              item.lensDirection ==
              (_direction == CameraLensDirection.front
                  ? CameraLensDirection.back
                  : CameraLensDirection.front),
        ) ??
        false;
    final canShoot = _cameraAvailable && !_busy;
    return SizedBox(
      height: 106,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton.filledTonal(
            tooltip: '相册',
            padding: EdgeInsets.zero,
            onPressed: _busy ? null : _openGallery,
            onLongPress: !kIsWeb && Platform.isAndroid && !_busy
                ? () => _refreshGallery(requestAccess: true)
                : null,
            icon: _galleryPreview != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.memory(
                      _galleryPreview!,
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
                  )
                : _thumbnail == null
                ? const Icon(Icons.photo_outlined)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(_thumbnail!.path),
                      width: 35,
                      height: 35,
                      fit: BoxFit.cover,
                      cacheWidth: 96,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.photo_outlined),
                    ),
                  ),
            iconSize: 26,
            style: IconButton.styleFrom(
              fixedSize: const Size.square(48),
              backgroundColor: const Color(0xFF232326),
              foregroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFF4D4D50), width: .6),
            ),
          ),
          CameraShutterButton(enabled: canShoot, onPressed: _takePhoto),
          IconButton.filledTonal(
            tooltip: '切换前后摄像头',
            onPressed: _busy || (!kIsWeb && !canSwitch) ? null : _switch,
            icon: const Icon(Icons.cameraswitch_outlined),
            iconSize: 27,
            style: IconButton.styleFrom(
              fixedSize: const Size.square(48),
              backgroundColor: const Color(0xFF232326),
              foregroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFF4D4D50), width: .6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _webCameraPreview() => ValueListenableBuilder<double>(
    valueListenable: _zoomDisplay,
    builder: (context, zoom, child) {
      final gain = math.pow(2, _ev).toDouble();
      return ColorFiltered(
        colorFilter: ColorFilter.matrix([
          gain, 0, 0, 0, 0, //
          0, gain, 0, 0, 0, //
          0, 0, gain, 0, 0, //
          0, 0, 0, 1, 0,
        ]),
        child: Transform.scale(scale: zoom, child: child),
      );
    },
    child: ValueListenableBuilder<double>(
      valueListenable: _strength,
      builder: (_, value, child) => BeautyPreview(
        beauty: _previewBeauty,
        lut: _lut?.cube,
        strength: _originalPreview ? 0 : value / 100,
        photo: const AssetImage(photoCover),
        alignment: Alignment.centerRight,
        child: Image.asset(
          photoCover,
          fit: BoxFit.cover,
          alignment: Alignment.centerRight,
        ),
      ),
    ),
  );

  Widget _review(XFile photo) => Transform(
    alignment: Alignment.center,
    transform: Matrix4.diagonal3Values(
      _guide.selfie && _mirrorSelfie ? -1 : 1,
      1,
      1,
    ),
    child: ColoredBox(
      color: Colors.black,
      child: Center(
        child: AspectRatio(
          aspectRatio: _aspect.portraitRatio,
          child: ClipRect(
            child: _filtered(
              kIsWeb
                  ? _webCameraPreview()
                  : Image.file(
                      File(photo.path),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Center(child: Text('无法预览这张照片，请重拍')),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
  PhotoBeauty get _previewBeauty =>
      _originalPreview ? const PhotoBeauty() : _photoBeauty;

  Widget _beautyOptions() => CameraBeautyPanel(
    values: _beauty,
    onValue: (name, value) => _setBeauty({name: value}),
    onNatural: () => _setBeauty(naturalBeauty, replace: true),
    onReset: () => _setBeauty({}, replace: true),
  );

  Widget _filtered(Widget preview) => ValueListenableBuilder<double>(
    valueListenable: _strength,
    child: preview,
    builder: (_, value, child) {
      final amount = _originalPreview ? 0.0 : value / 100;
      final effect = kIsWeb
          ? child!
          : BeautyPreview(
              beauty: _previewBeauty,
              lut: _lut?.cube,
              strength: amount,
              frames: _capture == null ? _beautyFrames : null,
              photo: _capture == null ? null : FileImage(File(_capture!.path)),
              quarterTurns: _capture == null && Platform.isAndroid
                  ? (_camera?.description.sensorOrientation ?? 0) ~/ 90
                  : 0,
              mirror: _capture == null && _guide.selfie && _mirrorSelfie,
              child: child!,
            );
      if (_filter == PhotoFilter.original) return effect;
      return ColorFiltered(
        colorFilter: ColorFilter.matrix(_filter.matrixAt(amount)),
        child: effect,
      );
    },
  );

  void _selectFilter(PhotoFilter filter, {LutChoice? lut, double? strength}) {
    if (_busy) return;
    final needsFrames = _needsBeautyFrames;
    _invalidateAdvice();
    setState(() {
      _filter = filter;
      _lut = lut;
      _strength.value =
          strength ?? (_filterStrength == 0 ? 65 : _filterStrength);
    });
    if (needsFrames == _needsBeautyFrames) return;
    if (!_needsBeautyFrames) _beautyFrames.clear();
    if (_capture == null && (_filterPanel || !_guidance || _guidanceFailed)) {
      unawaited(_enqueue(_syncPreviewStream));
    }
  }

  Widget _filterOptions() => CameraFilterPanel(
    selected: _filter,
    lut: _lut,
    strength: _strength,
    sample: _filterSample,
    previewPhoto: _capture != null && !kIsWeb
        ? FileImage(File(_capture!.path))
        : null,
    turns: !kIsWeb && Platform.isAndroid
        ? (_camera?.description.sensorOrientation ?? 0) ~/ 90
        : 0,
    mirror: _guide.selfie && _mirrorSelfie,
    onFilter: _selectFilter,
    onBrowse: (active) {
      _browsingLuts = active;
    },
    onLut: (lut) {
      if (mounted && (_panel == _CameraPanel.filters || _capture != null)) {
        _selectFilter(
          PhotoFilter.original,
          lut: lut,
          strength: lut.strength * 100,
        );
      }
    },
    onStrength: (value) {
      if (_busy) return;
      _invalidateAdvice();
      _strength.value = value;
    },
  );

  Widget _reviewControls() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
    child: Row(
      children: [
        Expanded(
          child: FilledButton.tonal(
            onPressed: _busy ? null : _retake,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
            child: const Text('重拍'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: FilledButton(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: _surface,
              minimumSize: const Size(0, 54),
            ),
            child: Text(
              _busy ? '处理中…' : '保存照片',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Corners extends CustomPainter {
  const _Corners(this.bounds, this.ready);

  final Rect bounds;
  final bool ready;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Rect.fromLTRB(
      bounds.left * size.width,
      bounds.top * size.height,
      bounds.right * size.width,
      bounds.bottom * size.height,
    );
    final paint = Paint()
      ..color = _accent.withValues(alpha: ready ? 0.98 : 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = ready ? 3 : 2.3
      ..strokeCap = StrokeCap.round;
    const length = 23.0;
    const radius = 8.0;
    void corner(Offset at, double x, double y) {
      canvas.drawPath(
        Path()
          ..moveTo(at.dx, at.dy + y * length)
          ..lineTo(at.dx, at.dy + y * radius)
          ..quadraticBezierTo(at.dx, at.dy, at.dx + x * radius, at.dy)
          ..lineTo(at.dx + x * length, at.dy),
        paint,
      );
    }

    corner(area.topLeft, 1, 1);
    corner(area.topRight, -1, 1);
    corner(area.bottomRight, -1, -1);
    corner(area.bottomLeft, 1, -1);
  }

  @override
  bool shouldRepaint(_Corners oldDelegate) =>
      bounds != oldDelegate.bounds || ready != oldDelegate.ready;
}

class _ThirdsGrid extends CustomPainter {
  const _ThirdsGrid();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.white.withValues(alpha: .36)
      ..strokeWidth = .75;
    for (final factor in [1 / 3, 2 / 3]) {
      canvas.drawLine(
        Offset(size.width * factor, 0),
        Offset(size.width * factor, size.height),
        line,
      );
      canvas.drawLine(
        Offset(0, size.height * factor),
        Offset(size.width, size.height * factor),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_ThirdsGrid oldDelegate) => false;
}
