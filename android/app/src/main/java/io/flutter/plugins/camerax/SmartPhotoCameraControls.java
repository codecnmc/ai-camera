package io.flutter.plugins.camerax;

import android.app.Activity;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraManager;
import android.content.Context;
import android.hardware.camera2.CaptureRequest;
import android.util.Range;
import androidx.annotation.OptIn;
import androidx.camera.camera2.interop.Camera2CameraControl;
import androidx.camera.camera2.interop.Camera2CameraInfo;
import androidx.camera.camera2.interop.CaptureRequestOptions;
import androidx.camera.camera2.interop.ExperimentalCamera2Interop;
import androidx.camera.core.CameraControl;
import androidx.camera.core.CameraInfo;
import androidx.core.content.ContextCompat;
import com.google.common.util.concurrent.FutureCallback;
import com.google.common.util.concurrent.Futures;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/**
 * 复用插件已绑定的 CameraControl，不另开 Camera2 会话。
 * 与插件同包是为了访问其 Pigeon 实例注册表；固定依赖 0.6.30，升级须回归验证。
 */
@OptIn(markerClass = ExperimentalCamera2Interop.class)
public final class SmartPhotoCameraControls {
  public static void attach(FlutterEngine engine, Activity activity) {
    new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "app.smartphoto/camera-controls")
        .setMethodCallHandler((call, result) -> {
          try {
            CameraAndroidCameraxPlugin plugin = (CameraAndroidCameraxPlugin) engine.getPlugins().get(CameraAndroidCameraxPlugin.class);
            if (plugin == null || plugin.proxyApiRegistrar == null) throw new IllegalStateException("相机尚未就绪");
            String cameraId = call.argument("cameraName");
            Number controlId = call.argument("control");
            if (cameraId == null || controlId == null) throw new IllegalArgumentException("缺少相机会话");
            
            CameraControl control = plugin.proxyApiRegistrar.getInstanceManager().getInstance(controlId.longValue());
            if (control == null) throw new IllegalStateException("相机会话已结束");
            CameraCharacteristics characteristics = ((CameraManager) activity.getSystemService(Context.CAMERA_SERVICE)).getCameraCharacteristics(cameraId);
            Range<Integer> isoRange = characteristics.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE);
            Range<Long> timeRange = characteristics.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE);
            Long frameMax = characteristics.get(CameraCharacteristics.SENSOR_INFO_MAX_FRAME_DURATION);
            long timeMax = timeRange == null ? 0L : Math.min(timeRange.getUpper(), Math.min(250000000L, frameMax == null ? 250000000L : frameMax));
            int[] caps = characteristics.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES);
            int[] wbModes = characteristics.get(CameraCharacteristics.CONTROL_AWB_AVAILABLE_MODES);
            Float minFocus = characteristics.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE);
            boolean manual = caps != null && Arrays.stream(caps).anyMatch(v -> v == CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR)
                && isoRange != null && timeRange != null;
            if (call.method.equals("capabilities")) {
              Map<String, Object> values = new HashMap<>();
              values.put("manual", manual);
              values.put("flash", Boolean.TRUE.equals(characteristics.get(CameraCharacteristics.FLASH_INFO_AVAILABLE)));
              values.put("isoMin", isoRange == null ? 0 : isoRange.getLower());
              values.put("isoMax", isoRange == null ? 0 : isoRange.getUpper());
              values.put("timeMin", timeRange == null ? 0L : timeRange.getLower());
              // 取景阶段限制至 1/4 秒，避免低帧率长曝光破坏操作响应。
              values.put("timeMax", timeMax);
              values.put("focusMax", minFocus == null ? 0.0 : minFocus.doubleValue());
              values.put("wbModes", wbModes == null ? new int[0] : wbModes);
              result.success(values);
              return;
            }
            if (!call.method.equals("apply")) { result.notImplemented(); return; }
            CaptureRequestOptions.Builder builder = new CaptureRequestOptions.Builder();
            Boolean auto = call.argument("auto");
            Number iso = call.argument("iso"), time = call.argument("timeNs");
            if (Boolean.TRUE.equals(auto)) {
              builder.setCaptureRequestOption(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON);
              builder.setCaptureRequestOption(CaptureRequest.CONTROL_AE_LOCK, false);
            } else if (iso != null || time != null) {
              if (!manual || iso == null || time == null || !isoRange.contains(iso.intValue()) ||
                  !timeRange.contains(time.longValue()) || time.longValue() > timeMax) {
                throw new IllegalArgumentException("设备不支持此 ISO 或快门时间");
              }
              builder.setCaptureRequestOption(CaptureRequest.CONTROL_AE_LOCK, false);
              builder.setCaptureRequestOption(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_OFF);
              builder.setCaptureRequestOption(CaptureRequest.SENSOR_SENSITIVITY, iso.intValue());
              builder.setCaptureRequestOption(CaptureRequest.SENSOR_EXPOSURE_TIME, time.longValue());
              builder.setCaptureRequestOption(CaptureRequest.SENSOR_FRAME_DURATION, Math.max(time.longValue(), Math.min(33333333L, frameMax == null ? 33333333L : frameMax)));
            }
            Number wb = call.argument("wb");
            if (wb != null) {
              if (wbModes == null || Arrays.stream(wbModes).noneMatch(v -> v == wb.intValue())) throw new IllegalArgumentException("不支持该白平衡");
              builder.setCaptureRequestOption(CaptureRequest.CONTROL_AWB_MODE, wb.intValue());
            }
            Boolean focusAuto = call.argument("focusAuto");
            Number focus = call.argument("focus");
            if (Boolean.TRUE.equals(focusAuto)) {
              builder.setCaptureRequestOption(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE);
            } else if (focus != null) {
              double value = focus.doubleValue();
              if (minFocus == null || minFocus <= 0 || !Double.isFinite(value) || value < 0 || value > minFocus) throw new IllegalArgumentException("不支持该手动对焦距离");
              builder.setCaptureRequestOption(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_OFF);
              builder.setCaptureRequestOption(CaptureRequest.LENS_FOCUS_DISTANCE, focus.floatValue());
            }
            Futures.addCallback(Camera2CameraControl.from(control).addCaptureRequestOptions(builder.build()),
                new FutureCallback<Void>() {
                  @Override public void onSuccess(Void ignored) { result.success(null); }
                  @Override public void onFailure(Throwable error) { result.error("camera_control", "相机未接受设置，请重试", null); }
                }, ContextCompat.getMainExecutor(activity));
          } catch (Exception error) { result.error("camera_control", error.getMessage(), null); }
        });
  }
}
