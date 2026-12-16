package com.example.gravity_login

import android.annotation.SuppressLint
import android.app.Dialog
import android.content.Context
import android.graphics.Color
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.ImageView
import android.widget.RelativeLayout
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.gravity_login/pow"
    private val AUDIO_CHANNEL = "com.example.gravity_login/audio"
    private val REALTIME_VOICE_CHANNEL = "com.example.gravity_login/realtime_voice"
    private val COOKIE_CHANNEL = "com.example.gravity_login/webview_cookies"
    private val META_AI_CHANNEL = "com.example.gravity_login/metaai"
    private var metaAiWebView: WebView? = null
    private var isMetaAiReady = false
    private var metaAiPendingCallback: ((String?, String?) -> Unit)? = null
    private var webView: WebView? = null
    private var isWasmReady = false
    private var pendingCallback: ((Int?) -> Unit)? = null
    private val readyCallbacks = mutableListOf<() -> Unit>()

    private var mediaPlayer: MediaPlayer? = null
    private var audioChannel: MethodChannel? = null
    private var realtimeVoiceDialog: Dialog? = null

    inner class JsBridge {
        @JavascriptInterface
        fun onReady() {
            runOnUiThread {
                isWasmReady = true
                for (cb in readyCallbacks) {
                    cb.invoke()
                }
                readyCallbacks.clear()
            }
        }

        @JavascriptInterface
        fun onError(msg: String) {
            runOnUiThread {
                isWasmReady = false
                val cb = pendingCallback
                pendingCallback = null
                cb?.invoke(null)
            }
        }

        @JavascriptInterface
        fun postResult(ans: Double) {
            runOnUiThread {
                val cb = pendingCallback
                pendingCallback = null
                if (ans < 0) {
                    cb?.invoke(null)
                } else {
                    cb?.invoke(ans.toInt())
                }
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Setup background headless WebView for DeepSeek PoW
        Handler(Looper.getMainLooper()).post {
            initWebView()
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "solve") {
                val challenge = call.argument<String>("challenge") ?: ""
                val salt = call.argument<String>("salt") ?: ""
                val expireAt = call.argument<Number>("expire_at")?.toLong() ?: 0L
                val difficulty = call.argument<Number>("difficulty")?.toDouble() ?: 0.0

                solvePoW(challenge, salt, expireAt, difficulty) { answer ->
                    runOnUiThread {
                        if (answer != null) {
                            result.success(answer)
                        } else {
                            result.error("SOLVE_FAILED", "PoW solver found no solution or timed out", null)
                        }
                    }
                }
            } else {
                result.notImplemented()
            }
        }

        // Setup native audio channel for ChatGPT neural voice streaming
        val aChan = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CHANNEL)
        audioChannel = aChan
        aChan.setMethodCallHandler { call, result ->
            when (call.method) {
                "playBytes" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes != null && bytes.isNotEmpty()) {
                        playAudioBytes(bytes) {
                            runOnUiThread {
                                audioChannel?.invokeMethod("onPlaybackComplete", null)
                            }
                        }
                        result.success(true)
                    } else {
                        result.error("EMPTY_BYTES", "No audio bytes provided", null)
                    }
                }
                "stop" -> {
                    stopAudio()
                    result.success(true)
                }
                "isPlaying" -> {
                    result.success(mediaPlayer?.isPlaying == true)
                }
                "muteBeep" -> {
                    val durationMs = (call.argument<Int>("durationMs") ?: 550).toLong()
                    muteRecognitionBeep(durationMs)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Setup native ChatGPT Realtime Voice Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REALTIME_VOICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "openVoiceMode" -> {
                    val token = call.argument<String>("token")
                    openRealtimeVoice(token)
                    result.success(true)
                }
                "closeVoiceMode" -> {
                    closeRealtimeVoice()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // Setup WebView CookieManager Channel (reads HttpOnly Google/Gemini cookies)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, COOKIE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getCookies" -> {
                    val url = call.argument<String>("url") ?: "https://gemini.google.com"
                    val cm = android.webkit.CookieManager.getInstance()
                    cm.flush()
                    val cookies = cm.getCookie(url) ?: ""
                    result.success(cookies)
                }
                else -> result.notImplemented()
            }
        }

        // Setup Meta AI hidden WebView fetch channel (bypasses TLS/__rd_verify 403)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, META_AI_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "sendPrompt" -> {
                    val prompt = call.argument<String>("prompt") ?: ""
                    val cookies = call.argument<String>("cookies") ?: ""
                    val lsd = call.argument<String>("lsd") ?: ""
                    val fbDtsg = call.argument<String>("fbDtsg") ?: ""
                    sendMetaAiPrompt(prompt, cookies, lsd, fbDtsg) { body, error ->
                        if (error != null) {
                            result.error("META_AI_ERR", error, null)
                        } else {
                            result.success(body ?: "")
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun playAudioBytes(bytes: ByteArray, onComplete: () -> Unit) {
        runOnUiThread {
            try {
                stopAudio()
                val tempFile = File(cacheDir, "chatgpt_voice_temp.aac")
                val fos = FileOutputStream(tempFile)
                fos.write(bytes)
                fos.flush()
                fos.close()

                val mp = MediaPlayer()
                mp.setDataSource(tempFile.absolutePath)
                mp.setOnPreparedListener {
                    it.start()
                }
                mp.setOnCompletionListener {
                    it.release()
                    mediaPlayer = null
                    onComplete()
                }
                mp.setOnErrorListener { it, _, _ ->
                    it.release()
                    mediaPlayer = null
                    onComplete()
                    true
                }
                mp.prepareAsync()
                mediaPlayer = mp
            } catch (e: Exception) {
                e.printStackTrace()
                mediaPlayer = null
                onComplete()
            }
        }
    }

    private fun stopAudio() {
        runOnUiThread {
            try {
                mediaPlayer?.let {
                    if (it.isPlaying) {
                        it.stop()
                    }
                    it.release()
                }
            } catch (e: Exception) {
                e.printStackTrace()
            } finally {
                mediaPlayer = null
            }
        }
    }

    private fun muteRecognitionBeep(durationMs: Long) {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
            val streams = intArrayOf(
                AudioManager.STREAM_NOTIFICATION,
                AudioManager.STREAM_SYSTEM,
                AudioManager.STREAM_RING,
                AudioManager.STREAM_MUSIC
            )
            val mutedByUs = mutableListOf<Int>()
            for (stream in streams) {
                try {
                    val alreadyMuted = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M) {
                        am.isStreamMute(stream)
                    } else {
                        false
                    }
                    if (!alreadyMuted) {
                        am.adjustStreamVolume(stream, AudioManager.ADJUST_MUTE, 0)
                        mutedByUs.add(stream)
                    }
                } catch (_: Exception) {}
            }
            if (mutedByUs.isNotEmpty()) {
                Handler(Looper.getMainLooper()).postDelayed({
                    for (stream in mutedByUs) {
                        try {
                            am.adjustStreamVolume(stream, AudioManager.ADJUST_UNMUTE, 0)
                        } catch (_: Exception) {}
                    }
                }, durationMs)
            }
        } catch (_: Exception) {}
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun openRealtimeVoice(token: String?) {
        runOnUiThread {
            if (realtimeVoiceDialog != null && realtimeVoiceDialog?.isShowing == true) {
                return@runOnUiThread
            }

            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M) {
                if (checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), 200)
                }
            }

            val dialog = Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
            val root = RelativeLayout(this)
            root.setBackgroundColor(Color.parseColor("#0F172A"))

            val wv = WebView(this)
            val cookieManager = android.webkit.CookieManager.getInstance()
            cookieManager.setAcceptCookie(true)
            cookieManager.setAcceptThirdPartyCookies(wv, true)

            wv.settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                databaseEnabled = true
                mediaPlaybackRequiresUserGesture = false
                allowFileAccess = true
                val defaultUa = userAgentString ?: ""
                if (defaultUa.contains("; wv)")) {
                    userAgentString = defaultUa.replace("; wv)", ")")
                }
            }

            // Automatically grant microphone permissions to ChatGPT for live voice streaming
            wv.webChromeClient = object : WebChromeClient() {
                override fun onPermissionRequest(request: PermissionRequest) {
                    runOnUiThread {
                        request.grant(request.resources)
                    }
                }
            }

            wv.webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    cookieManager.flush()
                    val currentUrl = url ?: ""
                    if (!currentUrl.contains("chatgpt.com")) return

                    val js = """
                        (function() {
                            var hasLoginBtn = !!document.querySelector('[data-testid="login-button"]') ||
                                Array.from(document.querySelectorAll('button, a')).some(function(el) {
                                    var t = (el.innerText || '').trim().toLowerCase();
                                    return t === 'log in' || t === 'sign up';
                                });

                            if (hasLoginBtn) {
                                return 'NEEDS_LOGIN';
                            }

                            if (!document.getElementById('gravity-clean-voice-css')) {
                                var style = document.createElement('style');
                                style.id = 'gravity-clean-voice-css';
                                style.innerHTML = 'header, nav, [data-testid="sidebar"], footer { opacity: 0 !important; pointer-events: none !important; }';
                                document.head.appendChild(style);
                            }

                            function tryClickVoice() {
                                var btn = document.querySelector('button[data-testid="composer-speech-button"]') ||
                                          document.querySelector('button[aria-label*="Start voice mode" i]') ||
                                          document.querySelector('button[aria-label*="voice" i]') ||
                                          document.querySelector('button[data-testid*="voice" i]');
                                if (btn) {
                                    btn.click();
                                    return true;
                                }
                                return false;
                            }
                            if (!tryClickVoice()) {
                                var interval = setInterval(function() {
                                    if (tryClickVoice()) {
                                        clearInterval(interval);
                                    }
                                }, 1200);
                                setTimeout(function() { clearInterval(interval); }, 15000);
                            }
                            return 'VOICE_TRIGGERED';
                        })();
                    """.trimIndent()
                    view?.evaluateJavascript(js) { res ->
                        if (res != null && res.contains("NEEDS_LOGIN")) {
                            android.widget.Toast.makeText(
                                this@MainActivity,
                                "Please Log in once to your ChatGPT account (avoids guest daily limit)",
                                android.widget.Toast.LENGTH_LONG
                            ).show()
                        }
                    }
                }
            }

            root.addView(wv, RelativeLayout.LayoutParams(
                RelativeLayout.LayoutParams.MATCH_PARENT,
                RelativeLayout.LayoutParams.MATCH_PARENT
            ))

            // Sleek Red End-Call button at bottom center
            val closeBtn = ImageView(this)
            closeBtn.setImageResource(android.R.drawable.ic_menu_close_clear_cancel)
            closeBtn.setColorFilter(Color.WHITE)
            val pad = (16 * resources.displayMetrics.density).toInt()
            closeBtn.setPadding(pad, pad, pad, pad)
            val closeBg = android.graphics.drawable.GradientDrawable().apply {
                shape = android.graphics.drawable.GradientDrawable.OVAL
                setColor(Color.parseColor("#EF4444"))
            }
            closeBtn.background = closeBg
            closeBtn.elevation = 10f * resources.displayMetrics.density

            val closeParams = RelativeLayout.LayoutParams(
                (58 * resources.displayMetrics.density).toInt(),
                (58 * resources.displayMetrics.density).toInt()
            ).apply {
                addRule(RelativeLayout.ALIGN_PARENT_BOTTOM)
                addRule(RelativeLayout.CENTER_HORIZONTAL)
                bottomMargin = (36 * resources.displayMetrics.density).toInt()
            }
            closeBtn.setOnClickListener {
                dialog.dismiss()
            }
            root.addView(closeBtn, closeParams)

            dialog.setContentView(root)
            dialog.setOnDismissListener {
                cookieManager.flush()
                wv.destroy()
                realtimeVoiceDialog = null
            }
            dialog.show()
            realtimeVoiceDialog = dialog

            wv.loadUrl("https://chatgpt.com")
        }
    }

    private fun closeRealtimeVoice() {
        runOnUiThread {
            realtimeVoiceDialog?.dismiss()
            realtimeVoiceDialog = null
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun initWebView() {
        try {
            val wv = WebView(applicationContext)
            wv.settings.javaScriptEnabled = true
            wv.settings.domStorageEnabled = true
            wv.addJavascriptInterface(JsBridge(), "AndroidBridge")

            // Load WASM from Flutter assets
            val assetPath = "flutter_assets/assets/sha3_wasm_v1.wasm"
            val wasmStream: InputStream = applicationContext.assets.open(assetPath)
            val wasmBytes = wasmStream.readBytes()
            wasmStream.close()
            val wasmBase64 = Base64.encodeToString(wasmBytes, Base64.NO_WRAP)

            val html = """
                <!DOCTYPE html>
                <html>
                <head>
                <script>
                var wasmInstance = null;
                async function initWasm(b64) {
                    try {
                        var bin = atob(b64);
                        var u8 = new Uint8Array(bin.length);
                        for (var i = 0; i < bin.length; i++) {
                            u8[i] = bin.charCodeAt(i);
                        }
                        var res = await WebAssembly.instantiate(u8.buffer);
                        wasmInstance = res.instance.exports;
                        window.AndroidBridge.onReady();
                    } catch (e) {
                        window.AndroidBridge.onError(e.toString());
                    }
                }
                function solve(challenge, salt, expireAt, difficulty) {
                    try {
                        if (!wasmInstance) {
                            window.AndroidBridge.postResult(-1);
                            return;
                        }
                        var prefix = salt + '_' + expireAt + '_';
                        var enc = new TextEncoder();
                        var cBytes = enc.encode(challenge);
                        var pBytes = enc.encode(prefix);
                        
                        var cPtr = wasmInstance.__wbindgen_export_0(cBytes.length, 1);
                        new Uint8Array(wasmInstance.memory.buffer).set(cBytes, cPtr);
                        
                        var pPtr = wasmInstance.__wbindgen_export_0(pBytes.length, 1);
                        new Uint8Array(wasmInstance.memory.buffer).set(pBytes, pPtr);
                        
                        var retPtr = wasmInstance.__wbindgen_add_to_stack_pointer(-16);
                        try {
                            wasmInstance.wasm_solve(retPtr, cPtr, cBytes.length, pPtr, pBytes.length, difficulty);
                            var view = new DataView(wasmInstance.memory.buffer);
                            var status = view.getInt32(retPtr, true);
                            if (status === 0) {
                                window.AndroidBridge.postResult(-1);
                                return;
                            }
                            var ans = view.getFloat64(retPtr + 8, true);
                            window.AndroidBridge.postResult(ans);
                        } finally {
                            wasmInstance.__wbindgen_add_to_stack_pointer(16);
                        }
                    } catch (err) {
                        window.AndroidBridge.postResult(-1);
                    }
                }
                </script>
                </head>
                <body onload="initWasm('$wasmBase64')"></body>
                </html>
            """.trimIndent()

            wv.loadDataWithBaseURL("https://chat.deepseek.com", html, "text/html", "UTF-8", null)
            webView = wv
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun solvePoW(
        challenge: String,
        salt: String,
        expireAt: Long,
        difficulty: Double,
        callback: (Int?) -> Unit
    ) {
        val executeSolve = {
            runOnUiThread {
                pendingCallback = callback
                val js = "solve('$challenge', '$salt', $expireAt, $difficulty);"
                webView?.evaluateJavascript(js, null)
            }
        }

        if (isWasmReady) {
            executeSolve()
        } else {
            readyCallbacks.add(executeSolve)
            if (webView == null) {
                initWebView()
            }
        }
    }

    inner class MetaAiJsBridge {
        @JavascriptInterface
        fun onResponse(body: String) {
            runOnUiThread {
                metaAiPendingCallback?.invoke(body, null)
                metaAiPendingCallback = null
            }
        }

        @JavascriptInterface
        fun onError(err: String) {
            runOnUiThread {
                metaAiPendingCallback?.invoke(null, err)
                metaAiPendingCallback = null
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun sendMetaAiPrompt(
        prompt: String,
        cookies: String,
        lsd: String,
        fbDtsg: String,
        callback: (String?, String?) -> Unit
    ) {
        runOnUiThread {
            metaAiPendingCallback = callback
            val cm = android.webkit.CookieManager.getInstance()
            cm.setAcceptCookie(true)
            if (cookies.isNotEmpty()) {
                for (part in cookies.split(";")) {
                    val trimmed = part.trim()
                    if (trimmed.isNotEmpty()) {
                        cm.setCookie("https://www.meta.ai", trimmed)
                    }
                }
                cm.flush()
            }

            val executeFetch = {
                val escapedPrompt = org.json.JSONObject.quote(prompt)
                val js = """
                    (async function() {
                      try {
                        var promptStr = $escapedPrompt;
                        // 1. Wait for Meta AI chat input to appear (fast 250ms poll)
                        var inputEl = null;
                        for (var t = 0; t < 40; t++) {
                          inputEl = document.querySelector('textarea, [contenteditable="true"][role="textbox"], div[contenteditable="true"]');
                          if (inputEl) break;
                          await new Promise(r => setTimeout(r, 250));
                        }
                        if (!inputEl) {
                          window.MetaAiBridge.onError('Meta AI chat input not found. Please re-login via Meta AI WebView.');
                          return;
                        }

                        // Snapshot body length before sending
                        var prevBody = document.body ? (document.body.innerText || '') : '';

                        // 2. Type prompt into Meta AI's real React input
                        inputEl.focus();
                        if (inputEl.tagName === 'TEXTAREA' || inputEl.tagName === 'INPUT') {
                          var setter = Object.getOwnPropertyDescriptor(window.HTMLTextAreaElement.prototype, 'value')?.set
                            || Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set;
                          if (setter) setter.call(inputEl, promptStr);
                          else inputEl.value = promptStr;
                          inputEl.dispatchEvent(new Event('input', { bubbles: true }));
                        } else {
                          document.execCommand('selectAll', false, null);
                          document.execCommand('insertText', false, promptStr);
                          inputEl.dispatchEvent(new InputEvent('input', { bubbles: true, data: promptStr }));
                        }

                        await new Promise(r => setTimeout(r, 150));

                        // 3. Click Send button or press Enter
                        var sendBtn = document.querySelector('button[aria-label*="Send" i], [role="button"][aria-label*="Send" i], [aria-label*="Submit" i], button[type="submit"]');
                        if (sendBtn && !sendBtn.disabled) {
                          sendBtn.click();
                        } else {
                          inputEl.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true }));
                          inputEl.dispatchEvent(new KeyboardEvent('keyup', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true }));
                        }

                        // 4. Extract reply after the prompt in document.body.innerText (works across / -> /prompt/uuid navigation!)
                        var extractReply = function() {
                          var bodyText = document.body ? (document.body.innerText || '') : '';
                          var idx = bodyText.lastIndexOf(promptStr);
                          if (idx === -1) return '';
                          var after = bodyText.slice(idx + promptStr.length).trim();
                          // Strip trailing input/footer placeholders
                          after = after.replace(/\n?(Ask anything\.\.\.|Message Meta AI.*|Meta AI can make mistakes.*)$/is, '').trim();
                          // Ignore loading/thinking placeholders
                          if (!after || after === '...' || after === 'Thinking...') return '';
                          return after;
                        };

                        var lastReply = '';
                        var stableTicks = 0;
                        for (var i = 0; i < 65; i++) {
                          await new Promise(r => setTimeout(r, 300));
                          var candidate = extractReply();
                          if (candidate && candidate.length > 1) {
                            if (candidate === lastReply) {
                              stableTicks++;
                              if (stableTicks >= 2) {
                                window.MetaAiBridge.onResponse(candidate);
                                return;
                              }
                            } else {
                              lastReply = candidate;
                              stableTicks = 0;
                            }
                          }
                        }

                        if (lastReply) {
                          window.MetaAiBridge.onResponse(lastReply);
                        } else {
                          window.MetaAiBridge.onError('Meta AI did not return a reply in time (URL: ' + window.location.href + ').');
                        }
                      } catch (e) {
                        window.MetaAiBridge.onError(String(e));
                      }
                    })();
                """.trimIndent()
                metaAiWebView?.evaluateJavascript(js, null)
            }

            // Hard 28s timeout so the UI can never hang forever
            Handler(Looper.getMainLooper()).postDelayed({
                if (metaAiPendingCallback != null) {
                    metaAiPendingCallback?.invoke(null, "Meta AI request timed out. Please try again or re-login.")
                    metaAiPendingCallback = null
                }
            }, 28000)

            if (metaAiWebView != null && isMetaAiReady) {
                executeFetch()
            } else {
                val wv = WebView(this)
                wv.alpha = 0f
                wv.settings.javaScriptEnabled = true
                wv.settings.domStorageEnabled = true
                wv.settings.userAgentString =
                    "Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
                wv.addJavascriptInterface(MetaAiJsBridge(), "MetaAiBridge")
                // Attach as 1x1 invisible view so Chromium renders & handles focus/events
                addContentView(wv, android.view.ViewGroup.LayoutParams(1, 1))
                wv.webViewClient = object : WebViewClient() {
                    override fun onPageFinished(view: WebView?, url: String?) {
                        if (url != null && url.contains("meta.ai") && !isMetaAiReady) {
                            view?.evaluateJavascript(
                                "(document.body && document.body.innerHTML.indexOf('__rd_verify') !== -1) ? 'CHALLENGE' : 'READY'"
                            ) { state ->
                                if (state != null && state.contains("CHALLENGE")) {
                                    // Wait for __rd_verify reload to finish
                                    return@evaluateJavascript
                                }
                                isMetaAiReady = true
                                if (metaAiPendingCallback != null) {
                                    executeFetch()
                                }
                            }
                        }
                    }
                }
                wv.loadUrl("https://www.meta.ai/")
                metaAiWebView = wv
            }
        }
    }

    override fun onDestroy() {
        stopAudio()
        webView?.destroy()
        webView = null
        metaAiWebView?.destroy()
        metaAiWebView = null
        super.onDestroy()
    }
}
