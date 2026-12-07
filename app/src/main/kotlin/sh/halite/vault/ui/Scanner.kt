package sh.halite.vault.ui

import android.Manifest
import android.content.pm.PackageManager
import android.util.Size
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import java.util.concurrent.Executors

/**
 * The camera preview; each frame's brightness plane (Y) goes to [onFrame], which hands it
 * to the core (the setup link never leaves Rust). [onFrame] returns true when the scan is
 * over. Asks for the camera permission when shown; [onDenied] if refused. The torch follows
 * [torchOn]; [onHasTorch] says whether the camera has a flash once it's open.
 */
@Composable
fun QrScanner(
    onFrame: (ByteArray, Int, Int, Int) -> Boolean,
    onDenied: () -> Unit,
    modifier: Modifier = Modifier,
    torchOn: Boolean = false,
    onHasTorch: (Boolean) -> Unit = {},
) {
    val context = LocalContext.current
    var granted by remember {
        mutableStateOf(ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED)
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        granted = ok
        if (!ok) onDenied()
    }
    LaunchedEffect(Unit) { if (!granted) ask.launch(Manifest.permission.CAMERA) }
    if (!granted) return

    val owner = LocalLifecycleOwner.current
    var camera by remember { mutableStateOf<Camera?>(null) }
    LaunchedEffect(camera, torchOn) {
        camera?.let { if (it.cameraInfo.hasFlashUnit()) it.cameraControl.enableTorch(torchOn) }
    }
    val executor = remember { Executors.newSingleThreadExecutor() }
    var buffer = remember { ByteArray(0) }
    Box(modifier) {
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { ctx ->
                val view = PreviewView(ctx)
                val providerFuture = ProcessCameraProvider.getInstance(ctx)
                providerFuture.addListener({
                    val provider = providerFuture.get()
                    val preview = Preview.Builder().build().also { it.surfaceProvider = view.surfaceProvider }
                    val analysis = ImageAnalysis.Builder()
                        .setResolutionSelector(
                            ResolutionSelector.Builder()
                                .setResolutionStrategy(ResolutionStrategy(Size(1280, 720), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER))
                                .build(),
                        )
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .build()
                    analysis.setAnalyzer(executor) { image ->
                        image.use {
                            val plane = it.planes[0]
                            val bytes = plane.buffer
                            val length = bytes.remaining()
                            if (buffer.size < length) buffer = ByteArray(length)
                            bytes.get(buffer, 0, length)
                            val frame = buffer.copyOf(length)
                            val done = onFrame(frame, it.width, it.height, plane.rowStride)
                            frame.fill(0)
                            if (done) ContextCompat.getMainExecutor(ctx).execute { provider.unbindAll() }
                        }
                    }
                    provider.unbindAll()
                    val bound = provider.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis)
                    camera = bound
                    onHasTorch(bound.cameraInfo.hasFlashUnit())
                }, ContextCompat.getMainExecutor(ctx))
                view
            },
        )
    }
    DisposableEffect(Unit) {
        onDispose {
            executor.shutdown()
            buffer.fill(0)
        }
    }
}
