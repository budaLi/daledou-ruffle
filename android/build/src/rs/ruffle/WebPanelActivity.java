package rs.ruffle;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.net.Uri;
import android.os.Bundle;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.webkit.CookieManager;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.TextView;

import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;

import org.json.JSONObject;

import java.io.ByteArrayInputStream;

public class WebPanelActivity extends Activity {
    private static final String PAGE_URL =
            "https://fight.pet.qq.com/newindex.html?wherefrom=31";
    private static final String TAG = "DldWebPanel";

    private WebView webView;
    private String expression = "";
    private String pageUrl = PAGE_URL;
    private int actionAttempts;

    @Override
    @SuppressLint("SetJavaScriptEnabled")
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        hideSystemUi();
        expression = getIntent().getStringExtra("expression");
        if (expression == null) {
            expression = "";
        }
        String requestedPage = getIntent().getStringExtra("pageUrl");
        if (requestedPage != null && !requestedPage.isEmpty()) {
            pageUrl = requestedPage;
        }

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(0xff08101c);
        webView = new WebView(this);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setLoadsImagesAutomatically(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
        settings.setUseWideViewPort(true);
        settings.setLoadWithOverviewMode(true);
        settings.setSupportZoom(true);
        settings.setBuiltInZoomControls(true);
        settings.setDisplayZoomControls(false);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setSupportMultipleWindows(false);
        settings.setUserAgentString(
                "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 "
                        + "(KHTML, like Gecko) Chrome/144.0.0.0 Mobile Safari/537.36"
        );
        WebView.setWebContentsDebuggingEnabled(false);
        installCookies();

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                installNoFlashGuard(view);
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, String url) {
                Uri uri = Uri.parse(url);
                String scheme = uri.getScheme();
                String host = uri.getHost();
                String path = uri.getPath() == null ? "" : uri.getPath();
                if (url.contains("weiduan")
                        || path.endsWith(".exe")
                        || path.endsWith(".msi")) {
                    Log.i(TAG, "Blocked microclient navigation");
                    return true;
                }
                boolean allowed = ("https".equalsIgnoreCase(scheme)
                        || "http".equalsIgnoreCase(scheme))
                        && host != null
                        && (host.equals("fight.pet.qq.com")
                        || host.endsWith(".fight.pet.qq.com")
                        || host.equals("fightimg.pet.qq.com")
                        || host.endsWith(".fightimg.pet.qq.com")
                        || host.equals("dld.qzapp.z.qq.com"));
                if (!allowed) {
                    Log.i(TAG, "Blocked external navigation: "
                            + scheme + "://" + host);
                }
                return !allowed;
            }

            @Override
            public WebResourceResponse shouldInterceptRequest(
                    WebView view,
                    WebResourceRequest request
            ) {
                String url = request.getUrl().toString();
                Uri uri = request.getUrl();
                String path = uri.getPath() == null ? "" : uri.getPath();
                if (url.contains("weiduan")
                        || path.endsWith(".exe")
                        || path.endsWith(".msi")) {
                    Log.i(TAG, "Blocked microclient resource");
                    return new WebResourceResponse(
                            "text/plain",
                            "utf-8",
                            new ByteArrayInputStream(new byte[0])
                    );
                }
                return null;
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                installNoFlashGuard(view);
                installPageCompatibility();
                actionAttempts = 0;
                runPanelAction();
            }
        });
        webView.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onCreateWindow(
                    WebView view,
                    boolean isDialog,
                    boolean isUserGesture,
                    android.os.Message resultMsg
            ) {
                Log.i(TAG, "Blocked popup window");
                return false;
            }
        });
        root.addView(webView, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
        ));
        addBackButton(root);
        setContentView(root);
        webView.loadUrl(pageUrl);
    }

    private void addBackButton(FrameLayout root) {
        TextView back = new TextView(this);
        back.setText("‹ 返回");
        back.setTextColor(Color.WHITE);
        back.setTextSize(15);
        back.setGravity(Gravity.CENTER);
        back.setPadding(dp(12), 0, dp(12), 0);
        back.setAlpha(0.82f);
        back.setElevation(dp(8));
        GradientDrawable background = new GradientDrawable();
        background.setColor(0xcc14233a);
        background.setCornerRadius(dp(18));
        background.setStroke(dp(1), 0x66ffffff);
        back.setBackground(background);
        back.setOnClickListener(view -> finish());
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                dp(78),
                dp(38),
                Gravity.BOTTOM | Gravity.START
        );
        params.setMargins(dp(14), 0, 0, dp(12));
        root.addView(back, params);
    }

    private void installPageCompatibility() {
        String script = "(function(){"
                + "if(!window.pet_ledou_obj){"
                + "window.pet_ledou_obj={C:function(){"
                + "var f=String(window.fightfunction||'');"
                + "var m=f.match(/fightbuy\\s*\\(\\s*(\\d+)/);"
                + "if(m){window.location.href='https://fight.pet.qq.com/actbuy.html?num=1&id='+m[1];return;}"
                + "if(f.indexOf('reloaddoudou')>=0){window.location.href='https://fight.pet.qq.com/vip.html';}"
                + "}};}"
                + "if(!window.fightfunction){window.fightfunction='';}"
                + "window.isFlashOpen=function(){return true;};"
                + "window.flashreload=function(){};"
                + "window.checkSwf=function(){};"
                + "})()";
        webView.evaluateJavascript(script, null);
    }

    private void installNoFlashGuard(WebView view) {
        view.evaluateJavascript(
                "(function(){"
                        + "window.isFlashOpen=function(){return true;};"
                        + "window.flashreload=function(){};"
                        + "window.checkSwf=function(){};"
                        + "})()",
                null
        );
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            hideSystemUi();
        }
    }

    private void hideSystemUi() {
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        WindowInsetsControllerCompat controller =
                WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
        controller.hide(WindowInsetsCompat.Type.systemBars());
        controller.setSystemBarsBehavior(
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        );
    }

    private void installCookies() {
        String cookie = getIntent().getStringExtra("dldCookie");
        if (cookie == null || cookie.isEmpty()) {
            return;
        }
        String enriched = cookie.trim();
        if (!enriched.endsWith(";")) {
            enriched += ";";
        }
        enriched += " chrometag=1; wherefrom=31; frompage=1;";
        CookieManager manager = CookieManager.getInstance();
        manager.setAcceptCookie(true);
        for (String url : new String[]{
                "https://fight.pet.qq.com/",
                "https://fightimg.pet.qq.com/",
                "https://dld.qzapp.z.qq.com/"
        }) {
            manager.setCookie(url, enriched + " path=/");
        }
        manager.flush();
    }

    private void runPanelAction() {
        if (expression.isEmpty() || actionAttempts >= 40) {
            return;
        }
        actionAttempts += 1;
        String script = "(function(){try{"
                + "if(!window.happyfight||!window.happyfight.homeuin)return 'wait';"
                + "eval(" + JSONObject.quote(expression) + ");"
                + "return 'ok';"
                + "}catch(e){return 'retry';}})()";
        webView.evaluateJavascript(script, result -> {
            if (result != null && result.contains("ok")) {
                return;
            }
            if (actionAttempts < 40) {
                webView.postDelayed(this::runPanelAction, 500L);
            }
        });
    }

    @Override
    protected void onDestroy() {
        if (webView != null) {
            webView.stopLoading();
            webView.loadUrl("about:blank");
            webView.clearHistory();
            webView.destroy();
            webView = null;
        }
        super.onDestroy();
    }
}
