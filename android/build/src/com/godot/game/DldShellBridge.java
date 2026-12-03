package com.godot.game;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Message;
import android.util.Log;
import android.view.Gravity;
import android.view.ViewGroup;
import android.webkit.CookieManager;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import java.util.concurrent.atomic.AtomicReference;

/**
 * Minimal Android bridge for the open-source edition.
 *
 * This class intentionally exposes only web login and opening the native
 * Ruffle player. It contains no task catalog, batch runner, scheduler, or
 * automatic gameplay methods.
 */
public final class DldShellBridge {
    private static final String LOGIN_URL =
            "https://dld.qzapp.z.qq.com/qpet/cgi-bin/phonepk?cmd=index&channel=0";
    private static final String SWF_URL =
            "https://fightimg.pet.qq.com/swf/gres/main/PetFunFight-v10.27.swf";

    private static final AtomicReference<Activity> ACTIVITY = new AtomicReference<>();
    private static FrameLayout cookieOverlay;
    private static volatile boolean cookieLoginOpen;
    private static volatile String cookieLoginResult = "";

    private DldShellBridge() {
    }

    public static void attach(Activity activity) {
        ACTIVITY.set(activity);
    }

    public static void detach(Activity activity) {
        ACTIVITY.compareAndSet(activity, null);
    }

    public static boolean openCookieLogin() {
        Activity current = ACTIVITY.get();
        if (current == null) {
            return false;
        }
        cookieLoginResult = "";
        cookieLoginOpen = true;
        current.runOnUiThread(() -> showCookieLogin(current));
        return true;
    }

    /**
     * Returns an empty string while waiting, a normalized Cookie after login,
     * or CANCELLED when the user closes the login window.
     */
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

    public static boolean openNativeRuffle(String cookie, String qq) {
        Activity current = ACTIVITY.get();
        if (current == null || cookie == null || cookie.isEmpty()) {
            return false;
        }
        try {
            Intent intent = new Intent(
                    current,
                    Class.forName("rs.ruffle.PlayerActivity")
            );
            intent.setData(Uri.parse(SWF_URL));
            intent.putExtra("dldCookie", cookie);
            intent.putExtra("dldQq", qq);
            current.startActivity(intent);
            return true;
        } catch (Exception error) {
            Log.e("DldShell", "Unable to start native Ruffle", error);
            return false;
        }
    }

    private static void showCookieLogin(Activity current) {
        if (cookieOverlay != null) {
            cookieOverlay.setVisibility(android.view.View.VISIBLE);
            cookieLoginOpen = true;
            return;
        }

        CookieManager cookieManager = CookieManager.getInstance();
        cookieManager.setAcceptCookie(true);

        FrameLayout overlay = new FrameLayout(current);
        overlay.setBackgroundColor(Color.rgb(8, 13, 23));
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
        toolbar.setBackgroundColor(Color.rgb(17, 27, 45));
        shell.addView(toolbar, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        TextView title = new TextView(current);
        title.setText("QQ 登录 · 自动获取 Cookie");
        title.setTextColor(Color.rgb(244, 241, 232));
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
                Toast.makeText(
                        current,
                        "尚未检测到完整登录 Cookie，请完成登录后重试",
                        Toast.LENGTH_SHORT
                ).show();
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
                        "该登录方式需要 QQ 客户端，请返回网页使用账号密码登录",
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
        webView.loadUrl(LOGIN_URL);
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
        CookieManager cookieManager = CookieManager.getInstance();

        for (String url : urls) {
            String cookie = cookieManager.getCookie(url);
            if (cookie == null) {
                continue;
            }
            openId = firstNonEmpty(openId, cookieValue(cookie, "openId"));
            accessToken = firstNonEmpty(accessToken, cookieValue(cookie, "accessToken"));
            newuin = firstNonEmpty(newuin, cookieValue(cookie, "newuin"));
        }
        if (openId.isEmpty() || accessToken.isEmpty() || newuin.isEmpty()) {
            return false;
        }

        cookieLoginResult = "openId=" + openId
                + "; accessToken=" + accessToken
                + "; newuin=" + newuin;
        current.runOnUiThread(DldShellBridge::closeCookieLogin);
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
}
