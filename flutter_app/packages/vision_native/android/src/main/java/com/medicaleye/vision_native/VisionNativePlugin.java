package com.medicaleye.vision_native;

import android.app.Activity;
import android.content.Context;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraManager;
import android.os.Build;
import android.util.DisplayMetrics;
import android.util.Size;
import android.util.SizeF;
import android.view.Display;
import android.view.Window;
import android.view.WindowManager;

import androidx.annotation.NonNull;

import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Native helpers for the vision-test tab:
 *  - getDisplayMetrics: real physical pixel density (xdpi / ydpi) and resolution
 *  - setBrightness: window-level brightness override (1.0 = max, -1 = system default)
 *  - getFrontCameraIntrinsics: focal length + sensor physical size for camera-based distance estimation
 */
public class VisionNativePlugin implements FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {

    private MethodChannel channel;
    private Context context;
    private Activity activity;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "medical_eye/vision_native");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        if (channel != null) {
            channel.setMethodCallHandler(null);
            channel = null;
        }
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        activity = null;
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override
    public void onDetachedFromActivity() {
        activity = null;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "getDisplayMetrics":
                try {
                    result.success(getDisplayMetrics());
                } catch (Exception e) {
                    result.error("METRICS_ERROR", e.getMessage(), null);
                }
                break;
            case "setBrightness":
                Double value = call.argument("value");
                setBrightness(value == null ? -1f : value.floatValue(), result);
                break;
            case "getFrontCameraIntrinsics":
                try {
                    result.success(getFrontCameraIntrinsics());
                } catch (Exception e) {
                    result.error("CAMERA_ERROR", e.getMessage(), null);
                }
                break;
            default:
                result.notImplemented();
        }
    }

    @SuppressWarnings("deprecation")
    private Map<String, Object> getDisplayMetrics() {
        DisplayMetrics dm = new DisplayMetrics();
        Display display;
        if (activity != null) {
            display = activity.getWindowManager().getDefaultDisplay();
        } else {
            WindowManager wm = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
            display = wm.getDefaultDisplay();
        }
        display.getRealMetrics(dm);

        Map<String, Object> m = new HashMap<>();
        m.put("xdpi", (double) dm.xdpi);
        m.put("ydpi", (double) dm.ydpi);
        m.put("widthPixels", dm.widthPixels);
        m.put("heightPixels", dm.heightPixels);
        m.put("densityDpi", dm.densityDpi);
        m.put("density", (double) dm.density);
        m.put("model", Build.MODEL);
        m.put("manufacturer", Build.MANUFACTURER);
        m.put("sdkInt", Build.VERSION.SDK_INT);
        return m;
    }

    private void setBrightness(final float value, final MethodChannel.Result result) {
        final Activity a = activity;
        if (a == null) {
            result.success(false);
            return;
        }
        a.runOnUiThread(new Runnable() {
            @Override
            public void run() {
                try {
                    Window window = a.getWindow();
                    WindowManager.LayoutParams lp = window.getAttributes();
                    lp.screenBrightness = value < 0 ? WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            : Math.min(1f, value);
                    window.setAttributes(lp);
                    result.success(true);
                } catch (Exception e) {
                    result.success(false);
                }
            }
        });
    }

    private Map<String, Object> getFrontCameraIntrinsics() throws Exception {
        CameraManager cm = (CameraManager) context.getSystemService(Context.CAMERA_SERVICE);
        if (cm == null) return null;
        for (String id : cm.getCameraIdList()) {
            CameraCharacteristics c = cm.getCameraCharacteristics(id);
            Integer facing = c.get(CameraCharacteristics.LENS_FACING);
            if (facing == null || facing != CameraCharacteristics.LENS_FACING_FRONT) continue;

            Map<String, Object> m = new HashMap<>();
            m.put("cameraId", id);
            float[] focal = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS);
            if (focal != null && focal.length > 0) m.put("focalLengthMm", (double) focal[0]);
            SizeF phys = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE);
            if (phys != null) {
                m.put("sensorWidthMm", (double) phys.getWidth());
                m.put("sensorHeightMm", (double) phys.getHeight());
            }
            Size pixels = c.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE);
            if (pixels != null) {
                m.put("pixelArrayWidth", pixels.getWidth());
                m.put("pixelArrayHeight", pixels.getHeight());
            }
            Integer orientation = c.get(CameraCharacteristics.SENSOR_ORIENTATION);
            if (orientation != null) m.put("sensorOrientation", orientation);
            return m;
        }
        return null;
    }
}
