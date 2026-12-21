package com.godot.game;

import android.Manifest;
import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Message;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.InputMethodManager;
import android.webkit.ConsoleMessage;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebStorage;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import java.util.Map;
import java.util.Queue;
import java.util.UUID;
import java.util.HashMap;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import java.io.InputStream;
import java.io.ByteArrayOutputStream;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.json.JSONObject;

/** Java entry point for the Rust implementation of all DLD tasks. */
public final class DldNativeBridge {
    static {
        System.loadLibrary("dld");
    }

    private static final ExecutorService EXECUTOR = Executors.newSingleThreadExecutor();
    private static final Map<String, String> RESULTS = new ConcurrentHashMap<>();
    private static final Map<String, Queue<String>> EVENTS = new ConcurrentHashMap<>();
    private static final String LOGIN_URL =
            "https://dld.qzapp.z.qq.com/qpet/cgi-bin/phonepk?cmd=index&channel=0";

    private static Activity activity;
    private static Context appContext;
    private static FrameLayout cookieOverlay;
    private static FrameLayout replayOverlay;
    private static WebView replayWebView;
    private static volatile boolean cookieLoginOpen;
    private static volatile String cookieLoginResult = "";

    private DldNativeBridge() {
    }

    private static native String listTasks();

    private static native String runTask(
            String cookie,
            String qq,
            String taskId,
            String dataDir,
            String operationId
    );

    public static String tasks() {
        return listTasks();
    }

    public static String startTask(String cookie, String qq, String taskId, String dataDir) {
        String operationId = UUID.randomUUID().toString();
        EVENTS.put(operationId, new ConcurrentLinkedQueue<>());
        EXECUTOR.execute(() -> {
            String result;
            try {
                result = runTask(cookie, qq, taskId, dataDir, operationId);
                if (result == null) {
                    result = "{\"ok\":false,\"error\":\"原生任务返回空结果\"}";
                }
            } catch (Throwable error) {
                result = "{\"ok\":false,\"error\":\"原生任务异常：" + escape(error.toString()) + "\"}";
            }
            RESULTS.put(operationId, result);
        });
        return operationId;
    }

    /** Returns an empty string while a task is still running. */
    public static String pollTask(String operationId) {
        return RESULTS.getOrDefault(operationId, "");
    }

    /** Returns newline-delimited JSON events and removes them from the queue. */
    public static String pollEvents(String operationId) {
        Queue<String> events = EVENTS.get(operationId);
        if (events == null) {
            return "";
        }
        StringBuilder output = new StringBuilder();
        String event;
        while ((event = events.poll()) != null) {
            if (output.length() > 0) {
                output.append('\n');
            }
            output.append(event);
        }
        return output.toString();
    }

    public static void attach(Activity currentActivity) {
        activity = currentActivity;
        appContext = currentActivity.getApplicationContext();
    }

    public static void detach(Activity currentActivity) {
        if (activity == currentActivity) {
            activity = null;
            appContext = null;
        }
    }

    public static boolean openCookieLogin() {
        Activity current = activity;
        if (current == null) {
            return false;
        }
        cookieLoginResult = "";
        cookieLoginOpen = true;
        current.runOnUiThread(() -> showCookieLogin(current));
        return true;
    }

    /** Empty while waiting, a normalized Cookie when captured, or CANCELLED. */
    public static String pollCookieLogin() {
        String result = cookieLoginResult;
        if (!result.isEmpty()) {
            cookieLoginResult = "";
            return "COOKIE:" + result;
        }
        if (!cookieLoginOpen) {
            return "CANCELLED";
        }
        return "";
    }

    public static boolean openReplay(String cookie, String qq) {
        return launchRufflePlayer(cookie, true);
    }

    public static boolean openLiveGame(String cookie, String qq) {
        Activity current = activity;
        if (current == null) {
            return false;
        }
        current.runOnUiThread(() -> showLiveGame(current, cookie, qq));
        return true;
    }

    public static boolean openNativeRuffle(String cookie, String qq) {
        return launchRufflePlayer(cookie, false);
    }

    private static boolean launchRufflePlayer(String cookie, boolean openReplayPanel) {
        Activity current = activity;
        if (current == null) {
            return false;
        }
        try {
            Intent intent = new Intent(
                    current,
                    Class.forName("rs.ruffle.PlayerActivity")
            );
            intent.setData(Uri.parse(
                    "https://fightimg.pet.qq.com/swf/gres/main/PetFunFight-v10.27.swf"
            ));
            intent.putExtra("dldCookie", cookie);
            if (openReplayPanel) {
                intent.putExtra("openReplayPanel", true);
            }
            current.startActivity(intent);
            return true;
        } catch (Exception error) {
            Log.e("DldRuffleLive", "原生 Ruffle 启动失败", error);
            return false;
        }
    }

    /** Called by the Rust worker for each task log message. */
    public static void onEvent(
            String operationId,
            String taskName,
            String message,
            String eventTime
    ) {
        Queue<String> events = EVENTS.get(operationId);
        if (events == null) {
            return;
        }
        try {
            JSONObject event = new JSONObject();
            event.put("time", eventTime);
            event.put("task", taskName);
            event.put("message", message);
            events.add(event.toString());
        } catch (Exception ignored) {
        }
    }

    // ------------------------------------------------------------------
    // 限时任务通知栏提醒
    // ------------------------------------------------------------------

    private static final String NOTIFY_CHANNEL_ID = "dld_time_task";
    private static final String NOTIFY_CHANNEL_NAME = "限时任务提醒";
    private static final int NOTIFY_PERMISSION_REQUEST = 1001;
    private static int notificationId = 1;

    /** 推送一条通知到通知栏；无上下文或无权限时返回 false。 */
    public static boolean notifyTimeTask(String title, String content) {
        Context context = appContext;
        if (context == null) {
            return false;
        }
        if (!hasNotificationPermission()) {
            return false;
        }
        try {
            NotificationManager manager =
                    (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) {
                return false;
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                NotificationChannel channel = new NotificationChannel(
                        NOTIFY_CHANNEL_ID,
                        NOTIFY_CHANNEL_NAME,
                        NotificationManager.IMPORTANCE_HIGH
                );
                channel.enableVibration(true);
                manager.createNotificationChannel(channel);
            }

            Intent launchIntent = context.getPackageManager()
                    .getLaunchIntentForPackage(context.getPackageName());
            if (launchIntent == null) {
                launchIntent = new Intent(context, GodotApp.class);
                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            }
            PendingIntent contentIntent = PendingIntent.getActivity(
                    context, 0, launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);

            Notification.Builder builder;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                builder = new Notification.Builder(context, NOTIFY_CHANNEL_ID);
            } else {
                builder = new Notification.Builder(context);
                builder.setPriority(Notification.PRIORITY_HIGH);
                builder.setDefaults(Notification.DEFAULT_ALL);
            }
            builder.setContentTitle(title)
                    .setContentText(content)
                    .setSmallIcon(context.getApplicationInfo().icon)
                    .setContentIntent(contentIntent)
                    .setAutoCancel(true);
            manager.notify(notificationId++, builder.build());
            return true;
        } catch (Exception error) {
            Log.e("DldNotify", "推送限时任务通知失败", error);
            return false;
        }
    }

    /** 当前是否允许发通知（Android 13 以下无需运行时权限，默认允许）。 */
    public static boolean hasNotificationPermission() {
        Context context = appContext;
        if (context == null) {
            return false;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    == PackageManager.PERMISSION_GRANTED;
        }
        return true;
    }

    /** 请求通知权限（Android 13+ 弹系统授权对话框）。 */
    public static boolean requestNotificationPermission() {
        Activity current = activity;
        if (current == null) {
            return false;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            current.requestPermissions(
                    new String[]{Manifest.permission.POST_NOTIFICATIONS},
                    NOTIFY_PERMISSION_REQUEST);
            return true;
        }
        return hasNotificationPermission();
    }

    private static void showCookieLogin(Activity current) {
        if (cookieOverlay != null) {
            cookieOverlay.setVisibility(View.VISIBLE);
            cookieLoginOpen = true;
            return;
        }

        CookieManager cookieManager = CookieManager.getInstance();
        cookieManager.setAcceptCookie(true);

        FrameLayout overlay = new FrameLayout(current);
        overlay.setBackgroundColor(Color.rgb(8, 15, 28));
        cookieOverlay = overlay;
        cookieLoginOpen = true;

        LinearLayout shell = new LinearLayout(current);
        shell.setOrientation(LinearLayout.VERTICAL);
        overlay.addView(shell, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));

        LinearLayout toolbar = new LinearLayout(current);
        toolbar.setGravity(Gravity.CENTER_VERTICAL);
        toolbar.setPadding(dp(current, 14), dp(current, 8), dp(current, 8), dp(current, 8));
        toolbar.setBackgroundColor(Color.rgb(17, 29, 49));
        shell.addView(toolbar, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        TextView title = new TextView(current);
        title.setText("QQ 登录 · 获取 Cookie");
        title.setTextColor(Color.rgb(241, 244, 248));
        title.setTextSize(18);
        toolbar.addView(title, new LinearLayout.LayoutParams(
                0,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                1f
        ));

        Button capture = new Button(current);
        capture.setText("读取");
        capture.setOnClickListener(view -> {
            if (!captureCookie(current)) {
                Toast.makeText(current, "尚未检测到登录 Cookie，请完成登录后重试", Toast.LENGTH_SHORT).show();
            }
        });
        toolbar.addView(capture);

        Button close = new Button(current);
        close.setText("关闭");
        close.setOnClickListener(view -> closeCookieLogin());
        toolbar.addView(close);

        WebView webView = new WebView(current);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setLoadWithOverviewMode(true);
        settings.setUseWideViewPort(true);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE);
        settings.setUserAgentString(
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                        + "AppleWebKit/537.36 (KHTML, like Gecko) "
                        + "Chrome/144.0.0.0 Safari/537.36"
        );
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            settings.setSafeBrowsingEnabled(true);
        }
        cookieManager.setAcceptThirdPartyCookies(webView, true);
        WebView.setWebContentsDebuggingEnabled(false);

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri uri = request.getUrl();
                String scheme = uri.getScheme();
                if ("http".equals(scheme) || "https".equals(scheme)) {
                    return false;
                }
                Toast.makeText(
                        current,
                        "该登录方式需要 QQ 客户端。请返回网页选择账号密码登录",
                        Toast.LENGTH_LONG
                ).show();
                return true;
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view, url);
                cookieManager.flush();
                captureCookie(current);
            }
        });
        webView.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onCreateWindow(
                    WebView view,
                    boolean isDialog,
                    boolean isUserGesture,
                    Message resultMsg
            ) {
                WebView.WebViewTransport transport =
                        (WebView.WebViewTransport) resultMsg.obj;
                transport.setWebView(view);
                resultMsg.sendToTarget();
                return true;
            }
        });

        shell.addView(webView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
        ));

        ViewGroup content = current.findViewById(android.R.id.content);
        content.addView(overlay, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));

        // 每次打开登录窗口都先退出网页账号：否则 WebView 会复用上一次的登录态，
        // 直接跳进游戏并再次提取同一个 newuin，账号列表里就永远只有一个账号。
        cookieManager.removeAllCookies(value -> {
            cookieManager.flush();
            webView.loadUrl(LOGIN_URL);
        });
        WebStorage.getInstance().deleteAllData();
    }

    private static void showLiveGame(Activity current, String cookie, String qq) {
        if (replayOverlay != null) {
            closeReplay();
        }
        installFightCookies(cookie);

        FrameLayout overlay = new FrameLayout(current);
        overlay.setBackgroundColor(Color.rgb(8, 15, 28));
        replayOverlay = overlay;

        LinearLayout shell = new LinearLayout(current);
        shell.setOrientation(LinearLayout.VERTICAL);
        overlay.addView(shell, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));

        LinearLayout toolbar = new LinearLayout(current);
        toolbar.setGravity(Gravity.CENTER_VERTICAL);
        toolbar.setPadding(dp(current, 14), dp(current, 8), dp(current, 8), dp(current, 8));
        toolbar.setBackgroundColor(Color.rgb(17, 29, 49));
        shell.addView(toolbar, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        TextView title = new TextView(current);
        title.setText("实时游戏 · Ruffle");
        title.setTextColor(Color.rgb(241, 244, 248));
        title.setTextSize(18);
        toolbar.addView(title, new LinearLayout.LayoutParams(
                0,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                1f
        ));

        Button refresh = new Button(current);
        refresh.setText("刷新");
        toolbar.addView(refresh);

        Button close = new Button(current);
        close.setText("关闭");
        close.setOnClickListener(view -> closeReplay());
        toolbar.addView(close);

        WebView webView = new WebView(current);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setJavaScriptCanOpenWindowsAutomatically(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setLoadWithOverviewMode(true);
        settings.setUseWideViewPort(true);
        settings.setSupportZoom(true);
        settings.setBuiltInZoomControls(true);
        settings.setDisplayZoomControls(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
        webView.setBackgroundColor(Color.BLACK);
        webView.setLayerType(View.LAYER_TYPE_HARDWARE, null);
        settings.setUserAgentString(
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                        + "AppleWebKit/537.36 (KHTML, like Gecko) "
                        + "Chrome/144.0.0.0 Safari/537.36"
        );
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true);
        WebView.setWebContentsDebuggingEnabled(BuildConfig.DEBUG);
        webView.addJavascriptInterface(new ReplayJsBridge(cookie), "DldReplay");
        replayWebView = webView;

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(
                    WebView view,
                    WebResourceRequest request
            ) {
                Uri uri = request.getUrl();
                if (!"GET".equalsIgnoreCase(request.getMethod())) {
                    return null;
                }
                if (isRuffleAssetUri(uri)) {
                    return fetchRuffleAsset(uri);
                }
                if ("fightimg.pet.qq.com".equals(uri.getHost())) {
                    return fetchCorsResource(uri.toString(), uri.getPath());
                }
                if ("fight.pet.qq.com".equals(uri.getHost())
                        && uri.getPath() != null
                        && uri.getPath().startsWith("/newindex.html")
                        && request.isForMainFrame()) {
                    return fetchLiveGamePage(uri.toString(), cookie);
                }
                return null;
            }

        });
        webView.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onConsoleMessage(ConsoleMessage message) {
                Log.d(
                        "DldRuffleLive",
                        message.message()
                                + " @" + message.lineNumber()
                                + ":" + message.sourceId()
                );
                return true;
            }
        });

        refresh.setOnClickListener(view -> webView.reload());
        Button fullPage = new Button(current);
        fullPage.setText("全页");
        fullPage.setOnClickListener(view -> webView.evaluateJavascript(
                "(function(){"
                        + "if(typeof window.dldToggleLiveView==='function')"
                        + "window.dldToggleLiveView();"
                        + "})()",
                null
        ));
        toolbar.addView(fullPage, toolbar.getChildCount() - 1);
        shell.addView(webView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
        ));

        ViewGroup content = current.findViewById(android.R.id.content);
        content.addView(overlay, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));
        webView.loadUrl("https://fight.pet.qq.com/newindex.html");
    }

    private static WebResourceResponse fetchLiveGamePage(String sourceUrl, String cookie) {
        HttpURLConnection connection = null;
        try {
            connection = (HttpURLConnection) new URL(sourceUrl).openConnection();
            connection.setConnectTimeout(15000);
            connection.setReadTimeout(30000);
            connection.setInstanceFollowRedirects(true);
            String currentCookie = CookieManager.getInstance()
                    .getCookie("https://fight.pet.qq.com/");
            if (currentCookie == null || currentCookie.isEmpty()) {
                currentCookie = cookie;
            }
            connection.setRequestProperty("Cookie", currentCookie);
            connection.setRequestProperty(
                    "User-Agent",
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                            + "AppleWebKit/537.36 (KHTML, like Gecko) "
                            + "Chrome/144.0.0.0 Safari/537.36"
            );
            connection.setRequestProperty(
                    "Accept",
                    "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
            );
            connection.setRequestProperty("Accept-Encoding", "identity");
            connection.setRequestProperty("Accept-Language", "zh-CN,zh;q=0.9");
            int status = connection.getResponseCode();
            if (status < 200 || status >= 300) {
                return null;
            }
            InputStream body = connection.getInputStream();
            String html = new String(readAllBytes(body), StandardCharsets.UTF_8);
            html = injectRuffleIntoLivePage(html);

            Map<String, String> headers = new HashMap<>();
            headers.put("Cache-Control", "no-store");
            headers.put("Access-Control-Allow-Origin", "*");
            return new WebResourceResponse(
                    "text/html",
                    "UTF-8",
                    200,
                    "OK",
                    headers,
                    new ByteArrayInputStream(html.getBytes(StandardCharsets.UTF_8))
            );
        } catch (Exception error) {
            Log.w("DldRuffleLive", "实时游戏页面加载失败", error);
            return null;
        } finally {
            if (connection != null) {
                connection.disconnect();
            }
        }
    }

    private static String injectRuffleIntoLivePage(String html) {
        String injection = """
                <meta name="viewport" content="width=1000,initial-scale=0.36,maximum-scale=2,user-scalable=yes">
                <style id="dld-live-static-style">
                  html.dld-game-only,
                  html.dld-game-only body {
                    background: #08101f !important;
                    overflow: hidden !important;
                  }
                  html.dld-game-only #fightmain * {
                    visibility: hidden !important;
                  }
                  html.dld-game-only #petmainswf,
                  html.dld-game-only #petmainswf * {
                    visibility: visible !important;
                  }
                  html.dld-game-only #petmainswf {
                    position: fixed !important;
                    left: 0 !important;
                    top: 0 !important;
                    width: 424px !important;
                    height: 254px !important;
                    margin: 0 !important;
                    padding: 0 !important;
                    overflow: hidden !important;
                    background: #000 !important;
                    transform-origin: top left !important;
                    z-index: 2147483647 !important;
                  }
                  html.dld-game-only #petmainswf ruffle-player,
                  html.dld-game-only #petmainswf object,
                  html.dld-game-only #petmainswf embed {
                    display: block !important;
                    width: 424px !important;
                    height: 254px !important;
                  }
                </style>
                <script>
                  window.addEventListener("error", function (event) {
                    console.error(
                      "DLD_LIVE_ERROR",
                      event.message,
                      event.filename,
                      event.lineno,
                      event.colno
                    );
                  });
                </script>
                <script src="https://fight.pet.qq.com/__dld_ruffle/live-bridge.js"></script>
                <script src="https://fight.pet.qq.com/__dld_ruffle/ruffle.js"></script>
                <script>
                  window.RufflePlayer = window.RufflePlayer || {};
                  window.RufflePlayer.config = {
                    polyfills: true,
                    autoplay: "on",
                    unmuteOverlay: "hidden",
                    letterbox: "on",
                    contextMenu: "off",
                    openUrlMode: "allow",
                    allowNetworking: "all",
                    quality: "low",
                    preferredRenderer: "wgpu-webgl",
                    frameRate: 30
                    ,wmode: "opaque"
                  };
                </script>
                """;
        String normalized = html
                .replace(
                        "http://fightimg.pet.qq.com",
                        "https://fightimg.pet.qq.com"
                )
                .replace(
                        "wmode=\"transparent\"",
                        "wmode=\"opaque\""
                );
        int headEnd = normalized.toLowerCase(Locale.ROOT).indexOf("<head>");
        if (headEnd < 0) {
            return injection + normalized;
        }
        int insertAt = headEnd + "<head>".length();
        return normalized.substring(0, insertAt)
                + injection
                + normalized.substring(insertAt);
    }

    private static void installFightCookies(String cookie) {
        CookieManager cookieManager = CookieManager.getInstance();
        cookieManager.setAcceptCookie(true);
        for (String url : new String[]{
                "https://fight.pet.qq.com/",
                "https://fightimg.pet.qq.com/",
                "https://dld.qzapp.z.qq.com/",
                "https://qq.com/"
        }) {
            cookieManager.setCookie(url, cookie + "; path=/");
        }
        cookieManager.flush();
    }

    private static boolean isRuffleAssetUri(Uri uri) {
        return "fight.pet.qq.com".equals(uri.getHost())
                && uri.getPath() != null
                && uri.getPath().startsWith("/__dld_ruffle/");
    }

    private static WebResourceResponse fetchRuffleAsset(Uri uri) {
        Activity current = activity;
        if (current == null) {
            return null;
        }
        String name = uri.getPath().substring("/__dld_ruffle/".length());
        if (name.contains("/") || name.contains("..")) {
            return null;
        }
        String mime;
        if ("ruffle.js".equals(name) || "live-bridge.js".equals(name)) {
            mime = "text/javascript";
        } else if (name.endsWith(".wasm")) {
            mime = "application/wasm";
        } else {
            return null;
        }
        try {
            InputStream input = current.getAssets().open("ruffle/" + name);
            Map<String, String> headers = new HashMap<>();
            headers.put("Cache-Control", "public, max-age=31536000, immutable");
            headers.put("Access-Control-Allow-Origin", "*");
            headers.put("Cross-Origin-Resource-Policy", "cross-origin");
            return new WebResourceResponse(mime, null, 200, "OK", headers, input);
        } catch (Exception error) {
            Log.w("DldRuffleLive", "内置 Ruffle 资源缺失: " + name, error);
            return null;
        }
    }

    private static byte[] readAllBytes(InputStream input) throws Exception {
        try (InputStream stream = input;
             ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[8192];
            int read;
            while ((read = stream.read(buffer)) >= 0) {
                output.write(buffer, 0, read);
            }
            return output.toByteArray();
        }
    }

    private static WebResourceResponse fetchCorsResource(String sourceUrl, String path) {
        HttpURLConnection connection = null;
        try {
            Activity current = activity;
            String cacheKey = current == null ? null : cacheKey(sourceUrl);
            File cacheDirectory = current == null
                    ? null
                    : new File(current.getCacheDir(), "fightimg-v1");
            File cachedBody = cacheKey == null
                    ? null
                    : new File(cacheDirectory, cacheKey + ".bin");
            File cachedMime = cacheKey == null
                    ? null
                    : new File(cacheDirectory, cacheKey + ".mime");
            if (cachedBody != null && cachedBody.isFile() && cachedMime.isFile()) {
                String mime = new String(
                        readFile(cachedMime),
                        StandardCharsets.UTF_8
                ).trim();
                return resourceResponse(mime, readFile(cachedBody));
            }

            connection = (HttpURLConnection) new URL(sourceUrl).openConnection();
            connection.setConnectTimeout(15000);
            connection.setReadTimeout(30000);
            connection.setInstanceFollowRedirects(true);
            connection.setRequestProperty(
                    "User-Agent",
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                            + "AppleWebKit/537.36 (KHTML, like Gecko) "
                            + "Chrome/144.0.0.0 Safari/537.36"
            );
            connection.setRequestProperty("Referer", "https://fight.pet.qq.com/replay.html");
            int status = connection.getResponseCode();
            if (status < 200 || status >= 300) {
                connection.disconnect();
                return null;
            }

            String mime = connection.getContentType();
            if (mime == null || mime.isEmpty()) {
                if (path != null && path.endsWith(".swf")) {
                    mime = "application/x-shockwave-flash";
                } else if (path != null && path.endsWith(".png")) {
                    mime = "image/png";
                } else if (path != null && path.endsWith(".jpg")
                        || path != null && path.endsWith(".jpeg")) {
                    mime = "image/jpeg";
                } else {
                    mime = "application/octet-stream";
                }
            }
            int separator = mime.indexOf(';');
            if (separator >= 0) {
                mime = mime.substring(0, separator);
            }

            byte[] body = readAllBytes(connection.getInputStream());
            if (cachedBody != null && cachedMime != null) {
                if (cacheDirectory != null) {
                    cacheDirectory.mkdirs();
                }
                writeCacheFile(cachedBody, body);
                writeCacheFile(cachedMime, mime.getBytes(StandardCharsets.UTF_8));
            }
            return resourceResponse(mime, body);
        } catch (Exception ignored) {
            if (connection != null) {
                connection.disconnect();
            }
            return null;
        }
    }

    private static WebResourceResponse resourceResponse(String mime, byte[] body) {
        Map<String, String> headers = new HashMap<>();
        headers.put("Access-Control-Allow-Origin", "*");
        headers.put("Access-Control-Allow-Headers", "*");
        headers.put("Access-Control-Allow-Methods", "GET, OPTIONS");
        headers.put("Cross-Origin-Resource-Policy", "cross-origin");
        headers.put("Cache-Control", "public, max-age=604800");
        return new WebResourceResponse(
                mime,
                null,
                200,
                "OK",
                headers,
                new ByteArrayInputStream(body)
        );
    }

    private static String cacheKey(String value) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-1");
        byte[] hash = digest.digest(value.getBytes(StandardCharsets.UTF_8));
        StringBuilder output = new StringBuilder(hash.length * 2);
        for (byte item : hash) {
            output.append(String.format(Locale.ROOT, "%02x", item & 0xff));
        }
        return output.toString();
    }

    private static byte[] readFile(File file) throws Exception {
        try (FileInputStream input = new FileInputStream(file)) {
            return readAllBytes(input);
        }
    }

    private static void writeFile(File file, byte[] value) throws Exception {
        try (FileOutputStream output = new FileOutputStream(file)) {
            output.write(value);
        }
    }

    private static void writeCacheFile(File target, byte[] value) throws Exception {
        File temporary = new File(target.getPath() + ".tmp");
        writeFile(temporary, value);
        if (!temporary.renameTo(target)) {
            target.delete();
            if (!temporary.renameTo(target)) {
                temporary.delete();
            }
        }
    }

    private static final class ReplayJsBridge {
        private static final String[] ALLOWED_REPLAY_QUERIES = {
                "cmd=view&kind=2&sub=1&selfuin=",
                "cmd=view&kind=2&sub=2&selfuin=",
                "cmd=viewother&id=",
                "cmd=showwulinmsg&type=",
                "cmd=showwulin",
                "cmd=topsixteen&id=",
                "cmd=showwulinrep&id=",
                "cmd=viewtoprep&id=",
                "cmd=couplefight&subtype=6&id=",
                "cmd=knightfight&op=view_top&id=",
                "cmd=knightfight&op=view_replay&id=",
                "cmd=knightfight&op=view_my_replay&id=",
                "cmd=knightfight&op=showknightfight&groundid=",
                "cmd=ascendheaven&op=showfeeds",
                "cmd=ascendheaven&op=view_my_replay&id=",
                "cmd=jianghudream&op=view_feeds",
                "cmd=jianghudream&op=view_my_replay&id=",
                "cmd=abyss_tide&op=showfeeds",
                "cmd=abyss_tide&op=view_my_replay&id=",
                "cmd=thronesbattle&op=records",
                "cmd=thronesbattle&op=showreplay&repid=",
                "cmd=viewlist"
        };

        private final String cookie;

        ReplayJsBridge(String cookie) {
            this.cookie = cookie;
        }

        private static boolean isAllowedReplayUrl(String relativeUrl) {
            if (relativeUrl == null || relativeUrl.length() > 640
                    || !relativeUrl.startsWith("/cgi-bin/petpk?")) {
                return false;
            }
            String query = relativeUrl.substring("/cgi-bin/petpk?".length());
            if (query.isEmpty() || query.length() > 512) {
                return false;
            }
            for (int i = 0; i < query.length(); i++) {
                char c = query.charAt(i);
                boolean ok = (c >= '0' && c <= '9')
                        || (c >= 'a' && c <= 'z')
                        || (c >= 'A' && c <= 'Z')
                        || c == '_' || c == '=' || c == '&' || c == '.' || c == '%' || c == '-';
                if (!ok) {
                    return false;
                }
            }
            for (String prefix : ALLOWED_REPLAY_QUERIES) {
                if (query.startsWith(prefix)) {
                    return true;
                }
            }
            return false;
        }

        @JavascriptInterface
        public String fetchUrl(String relativeUrl) {
            if (!isAllowedReplayUrl(relativeUrl)) {
                return "{\"result\":\"-999\",\"msg\":\"非法的战斗数据地址\"}";
            }
            HttpURLConnection connection = null;
            try {
                URL url = new URL("https://fight.pet.qq.com" + relativeUrl);
                connection = (HttpURLConnection) url.openConnection();
                connection.setConnectTimeout(15000);
                connection.setReadTimeout(30000);
                connection.setInstanceFollowRedirects(true);
                connection.setRequestProperty(
                        "User-Agent",
                        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                                + "AppleWebKit/537.36 (KHTML, like Gecko) "
                                + "Chrome/144.0.0.0 Safari/537.36"
                );
                connection.setRequestProperty(
                        "Accept",
                        "application/json, text/javascript, */*; q=0.01"
                );
                if (relativeUrl.indexOf("cmd=viewother&id=") < 0) {
                    String currentCookie = CookieManager.getInstance()
                            .getCookie("https://fight.pet.qq.com/");
                    if (currentCookie == null || currentCookie.isEmpty()) {
                        currentCookie = cookie;
                    }
                    connection.setRequestProperty("Cookie", currentCookie + "; chrometag=1");
                    connection.setRequestProperty(
                            "Referer",
                            "https://fight.pet.qq.com/replay.html"
                    );
                    connection.setRequestProperty("X-Requested-With", "XMLHttpRequest");
                }
                int status = connection.getResponseCode();
                InputStream body = status >= 200 && status < 300
                        ? connection.getInputStream()
                        : connection.getErrorStream();
                if (body == null) {
                    return "{\"result\":\"-999\",\"msg\":\"战斗数据接口无响应\"}";
                }
                byte[] bytes = readAll(body);
                return new String(bytes, Charset.forName("GBK"));
            } catch (Exception error) {
                try {
                    return new JSONObject()
                            .put("result", "-999")
                            .put("msg", "战斗数据请求失败: " + error)
                            .toString();
                } catch (Exception ignored) {
                    return "{\"result\":\"-999\",\"msg\":\"战斗数据请求失败\"}";
                }
            } finally {
                if (connection != null) {
                    connection.disconnect();
                }
            }
        }

        private byte[] readAll(InputStream input) throws Exception {
            try (InputStream stream = input;
                 ByteArrayOutputStream output = new ByteArrayOutputStream()) {
                byte[] buffer = new byte[8192];
                int read;
                while ((read = stream.read(buffer)) >= 0) {
                    output.write(buffer, 0, read);
                }
                return output.toByteArray();
            }
        }
    }

    private static void closeReplay() {
        FrameLayout overlay = replayOverlay;
        WebView webView = replayWebView;
        replayOverlay = null;
        replayWebView = null;
        if (overlay != null) {
            ViewGroup parent = (ViewGroup) overlay.getParent();
            if (parent != null) {
                parent.removeView(overlay);
            }
            overlay.removeAllViews();
        }
        if (webView != null) {
            webView.stopLoading();
            webView.removeJavascriptInterface("DldReplay");
            webView.loadUrl("about:blank");
            webView.clearHistory();
            webView.destroy();
        }
    }

    private static boolean captureCookie(Activity current) {
        String[] urls = {
                "https://dld.qzapp.z.qq.com/",
                "https://dld.3g.qq.com/",
                "https://fight.pet.qq.com/",
                "https://qq.com/"
        };
        String openId = "";
        String accessToken = "";
        String newuin = "";
        String fallbackOpenId = "";
        String fallbackAccessToken = "";
        String fallbackNewuin = "";
        CookieManager cookieManager = CookieManager.getInstance();

        // 优先使用同一域名下完整的一组凭据，避免旧账号残留的 openId 和新账号的
        // accessToken 拼在一起，保存出一个“能解析但登不上”的账号。
        for (String url : urls) {
            String cookie = cookieManager.getCookie(url);
            if (cookie == null) {
                continue;
            }
            String currentOpenId = cookieValue(cookie, "openId");
            String currentAccessToken = cookieValue(cookie, "accessToken");
            String currentNewuin = cookieValue(cookie, "newuin");
            if (!currentOpenId.isEmpty()
                    && !currentAccessToken.isEmpty()
                    && !currentNewuin.isEmpty()) {
                openId = currentOpenId;
                accessToken = currentAccessToken;
                newuin = currentNewuin;
                break;
            }
            fallbackOpenId = firstNonEmpty(fallbackOpenId, currentOpenId);
            fallbackAccessToken = firstNonEmpty(fallbackAccessToken, currentAccessToken);
            fallbackNewuin = firstNonEmpty(fallbackNewuin, currentNewuin);
        }
        if (openId.isEmpty() || accessToken.isEmpty() || newuin.isEmpty()) {
            // 登录过程把三项写在不同的域名下时，退回原来的跨域名合并方式
            openId = firstNonEmpty(openId, fallbackOpenId);
            accessToken = firstNonEmpty(accessToken, fallbackAccessToken);
            newuin = firstNonEmpty(newuin, fallbackNewuin);
        }
        if (openId.isEmpty() || accessToken.isEmpty() || newuin.isEmpty()) {
            return false;
        }

        cookieLoginResult = "openId=" + openId
                + "; accessToken=" + accessToken
                + "; newuin=" + newuin;
        current.runOnUiThread(DldNativeBridge::closeCookieLogin);
        return true;
    }

    private static void closeCookieLogin() {
        cookieLoginOpen = false;
        FrameLayout overlay = cookieOverlay;
        cookieOverlay = null;
        if (overlay != null) {
            ViewGroup parent = (ViewGroup) overlay.getParent();
            if (parent != null) {
                parent.removeView(overlay);
            }
            overlay.removeAllViews();
        }
    }

    private static String cookieValue(String cookie, String key) {
        for (String part : cookie.split(";")) {
            String trimmed = part.trim();
            int separator = trimmed.indexOf('=');
            if (separator <= 0) {
                continue;
            }
            if (key.equals(trimmed.substring(0, separator))) {
                return trimmed.substring(separator + 1).trim();
            }
        }
        return "";
    }

    private static String firstNonEmpty(String current, String candidate) {
        return current.isEmpty() ? candidate : current;
    }


    private static int dp(Activity activity, int value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }

    private static String escape(String text) {
        return text
                .replace("\\", "\\\\")
                .replace("\"", "\\\"")
                .replace("\n", "\\n")
                .replace("\r", "\\r");
    }
}

