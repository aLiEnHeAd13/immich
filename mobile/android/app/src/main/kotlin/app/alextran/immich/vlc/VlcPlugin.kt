package app.alextran.immich.vlc

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Separate subclass so it never collides with FileProviders of other libraries. */
class VlcFileProvider : FileProvider()

/** Opens a cached video file in VLC. */
class VlcPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
  private var context: Context? = null
  private var channel: MethodChannel? = null

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    context = binding.applicationContext
    channel = MethodChannel(binding.binaryMessenger, "immich_zoom/vlc").also {
      it.setMethodCallHandler(this)
    }
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel?.setMethodCallHandler(null)
    channel = null
    context = null
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    if (call.method == "isInstalled") {
      val installed = try {
        context?.packageManager?.getPackageInfo("org.videolan.vlc", 0) != null
      } catch (e: PackageManager.NameNotFoundException) {
        false
      }
      result.success(installed)
      return
    }
    if (call.method != "open") {
      result.notImplemented()
      return
    }
    val ctx = context
    val path = call.argument<String>("path")
    if (ctx == null || path == null) {
      result.error("invalid_args", "Missing context or path", null)
      return
    }

    try {
      val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.vlcprovider", File(path))
      val intent = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(uri, "video/*")
        setPackage("org.videolan.vlc")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      ctx.startActivity(intent)
      result.success("ok")
    } catch (e: ActivityNotFoundException) {
      result.success("not_installed")
    } catch (e: Exception) {
      result.error("open_failed", e.message, null)
    }
  }
}
