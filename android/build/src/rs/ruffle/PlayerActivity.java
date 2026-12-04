package rs.ruffle;

import android.app.Activity;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.os.Build;
import android.os.Bundle;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.util.Log;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import android.webkit.ConsoleMessage;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebChromeClient;
import android.webkit.WebViewClient;

import org.json.JSONObject;

import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;

import com.google.androidgamesdk.GameActivity;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.BiConsumer;
import java.util.function.BooleanSupplier;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class PlayerActivity extends GameActivity {
    private static final long GAME_SHELL_REVEAL_DELAY_MS = 2800L;

    static {
        System.loadLibrary("ruffle_android");
    }

    private long eventLoopHandle = 0;
    private FrameLayout gamePanelOverlay;
    private WebView gamePanelWebView;
    private HorizontalScrollView bottomNavigation;
    private TextView bottomNavigationHandle;
    private LinearLayout friendRail;
    private TextView friendRailHandle;
    private boolean bottomNavigationExpanded;
    private boolean friendRailExpanded;
    private static boolean webViewDataDirectoryConfigured;
    private final ExecutorService gamePanelExecutor = Executors.newSingleThreadExecutor();
    private AudioManager audioManager;
    private AudioFocusRequest audioFocusRequest;
    private boolean hasAudioFocus;
    private boolean surfaceBudgetApplied;
    private final Runnable revealGameShell = () -> setGameShellVisible(true, true);
    private volatile String lastBattleCommand;
    private volatile String lastBattleResponse;

    public interface CrashCallback {
        void onCrash(String message);
    }

    private static native void nativeInit(CrashCallback callback);
    private native void nativeCallFlash(String functionName, String json);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        configureWebViewDataDirectory();
        nativeInit(message -> {
            Log.e("DldRuffleCrash", message);
            try (FileOutputStream output = new FileOutputStream(
                    new File(getFilesDir(), "ruffle-panic.log"), true)) {
                output.write("\n--- Ruffle panic ---\n".getBytes(StandardCharsets.UTF_8));
                output.write(message.getBytes(StandardCharsets.UTF_8));
            } catch (Exception error) {
                Log.e("DldRuffleCrash", "Unable to persist panic", error);
            }
            runOnUiThread(() ->
                    Toast.makeText(this, "Ruffle: " + message, Toast.LENGTH_LONG).show()
            );
        });
        super.onCreate(savedInstanceState);
        audioManager = (AudioManager) getSystemService(AUDIO_SERVICE);
        setVolumeControlStream(AudioManager.STREAM_MUSIC);
        requestGameAudioFocus();
        hideSystemUi();
        addGameShell();
        configureSurfaceBudget();
    }

    private static synchronized void configureWebViewDataDirectory() {
        if (!webViewDataDirectoryConfigured && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            WebView.setDataDirectorySuffix("dld_ruffle_player");
            webViewDataDirectoryConfigured = true;
        }
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            hideSystemUi();
            requestGameAudioFocus();
            configureSurfaceBudget();
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        requestGameAudioFocus();
    }

    @Override
    protected void onPause() {
        abandonGameAudioFocus();
        super.onPause();
    }

    @Override
    public void onBackPressed() {
        WebView panel = gamePanelWebView;
        if (panel != null) {
            panel.evaluateJavascript(
                    "(window.__dldBack ? window.__dldBack() : false)",
                    handled -> {
                        if (!"true".equals(handled)) {
                            closeGamePanel();
                        }
                    }
            );
            return;
        }
        super.onBackPressed();
    }

    @Override
    protected void onDestroy() {
        getWindow().getDecorView().removeCallbacks(revealGameShell);
        closeGamePanel();
        abandonGameAudioFocus();
        gamePanelExecutor.shutdownNow();
        super.onDestroy();
    }

    private void requestGameAudioFocus() {
        if (audioManager == null || hasAudioFocus) {
            return;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (audioFocusRequest == null) {
                audioFocusRequest = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                        .setAudioAttributes(new AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_GAME)
                                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                .build())
                        .setWillPauseWhenDucked(false)
                        .build();
            }
            hasAudioFocus = audioManager.requestAudioFocus(audioFocusRequest)
                    == AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        } else {
            hasAudioFocus = audioManager.requestAudioFocus(
                    null,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        }
    }

    private void abandonGameAudioFocus() {
        if (audioManager == null || !hasAudioFocus) {
            return;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && audioFocusRequest != null) {
            audioManager.abandonAudioFocusRequest(audioFocusRequest);
        } else {
            audioManager.abandonAudioFocus(null);
        }
        hasAudioFocus = false;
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

    private void addGameShell() {
        reserveBottomNavigationSpace(false);
        addBottomNavigation();
        addFriendRail();
        setGameShellVisible(false, false);
        View anchor = mSurfaceView != null ? mSurfaceView : getWindow().getDecorView();
        anchor.postDelayed(revealGameShell, GAME_SHELL_REVEAL_DELAY_MS);
    }

    private void setGameShellVisible(boolean visible, boolean animate) {
        View[] shellViews = {
                bottomNavigation,
                bottomNavigationHandle,
                friendRail,
                friendRailHandle
        };
        for (View view : shellViews) {
            if (view == null) {
                continue;
            }
            view.animate().cancel();
            if (!visible) {
                view.setAlpha(0f);
                view.setVisibility(View.INVISIBLE);
                continue;
            }
            view.setAlpha(animate ? 0f : 1f);
            view.setVisibility(View.VISIBLE);
            view.bringToFront();
            if (animate) {
                view.animate()
                        .alpha(1f)
                        .setDuration(220L)
                        .start();
            }
        }
    }

    /**
     * The SWF is authored at 800x400. Rendering a 2400px-wide Android surface
     * wastes GPU memory and can stall battle transitions without improving the
     * Flash bitmap. Keep a 2x reference resolution and let the compositor scale
     * to the physical display.
     */
    private void configureSurfaceBudget() {
        SurfaceView surface = mSurfaceView;
        if (surface == null || surfaceBudgetApplied) {
            return;
        }
        surface.post(() -> {
            int width = surface.getWidth();
            int height = surface.getHeight();
            int longest = Math.max(width, height);
            if (width <= 0 || height <= 0) {
                return;
            }
            if (longest <= 1600) {
                surfaceBudgetApplied = true;
                return;
            }
            float scale = 1600f / longest;
            int targetWidth = Math.max(1, Math.round(width * scale));
            int targetHeight = Math.max(1, Math.round(height * scale));
            SurfaceHolder holder = surface.getHolder();
            holder.setFixedSize(targetWidth, targetHeight);
            surfaceBudgetApplied = true;
            Log.i("DldRuffleLive", "Surface budget " + width + "x" + height
                    + " -> " + targetWidth + "x" + targetHeight);
        });
    }

    private void reserveBottomNavigationSpace(boolean expanded) {
        if (mSurfaceView == null) {
            return;
        }
        ViewGroup.LayoutParams params = mSurfaceView.getLayoutParams();
        if (params instanceof ViewGroup.MarginLayoutParams margins) {
            margins.bottomMargin = expanded ? dp(50) : 0;
            mSurfaceView.setLayoutParams(margins);
        }
    }

    private void addBottomNavigation() {
        HorizontalScrollView scroll = new HorizontalScrollView(this);
        bottomNavigation = scroll;
        scroll.setHorizontalScrollBarEnabled(false);
        GradientDrawable navigationBackground = new GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                new int[]{0xf215273f, 0xf20b1626, 0xf2070f1c}
        );
        navigationBackground.setStroke(dp(1), 0x99f0bd5a);
        scroll.setBackground(navigationBackground);
        scroll.setElevation(dp(10));

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(6), 0, dp(6), 0);
        scroll.addView(row, new HorizontalScrollView.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));

        addMenuButton(row, "返回助手", view -> finish());
        String[][] actions = {
                {"角色", "character"},
                {"商店", "shop"},
                {"背包", "bag"},
                {"黄历", "calendar"},
                {"必做", "daily_task"},
                {"任务", "task"},
                {"能力强化", "upgrade"},
                {"经脉", "meridian"},
                {"佣兵", "mercenary"},
                {"斗神塔", "tower"},
                {"帮派", "faction"},
                {"排行", "ranking"},
                {"乐斗江湖", "world"}
        };
        for (String[] action : actions) {
            addMenuButton(
                    row,
                    action[0],
                    view -> openPanelFromDrawer(action[1], action[0])
            );
        }
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                dp(50),
                Gravity.BOTTOM
        );
        getWindow().addContentView(scroll, params);
        scroll.bringToFront();
        addBottomNavigationHandle();
        scroll.post(() -> setBottomNavigationExpanded(false, false));
    }

    private void addBottomNavigationHandle() {
        TextView handle = createDrawerHandle("功能 ▲", false);
        bottomNavigationHandle = handle;
        handle.setOnTouchListener(createSwipeHandleListener(
                false,
                true,
                () -> bottomNavigationExpanded,
                this::setBottomNavigationExpanded
        ));
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                dp(76),
                dp(26),
                Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL
        );
        getWindow().addContentView(handle, params);
        handle.bringToFront();
    }

    private void addFriendRail() {
        LinearLayout rail = new LinearLayout(this);
        friendRail = rail;
        rail.setOrientation(LinearLayout.VERTICAL);
        rail.setGravity(Gravity.CENTER);
        rail.setPadding(dp(2), dp(3), dp(2), dp(3));
        GradientDrawable background = new GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                new int[]{0xee1b3658, 0xe6102035, 0xee070f1c}
        );
        background.setCornerRadius(dp(12));
        background.setStroke(dp(1), 0xccffd76a);
        rail.setBackground(background);
        rail.setElevation(dp(9));

        String[][] friends = {
                {"好友", "friends"},
                {"帮友", "faction_friends"},
                {"斗友", "fight_friends"}
        };
        for (String[] friend : friends) {
            addMenuButton(
                    rail,
                    friend[0],
                    view -> openPanelFromDrawer(friend[1], friend[0])
            );
        }
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                dp(58),
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.END | Gravity.CENTER_VERTICAL
        );
        params.setMargins(0, 0, dp(7), dp(50));
        getWindow().addContentView(rail, params);
        rail.bringToFront();
        addFriendRailHandle();
        rail.post(() -> setFriendRailExpanded(false, false));
    }

    private void addFriendRailHandle() {
        TextView handle = createDrawerHandle("社\n交", true);
        friendRailHandle = handle;
        handle.setOnTouchListener(createSwipeHandleListener(
                true,
                true,
                () -> friendRailExpanded,
                this::setFriendRailExpanded
        ));
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                dp(30),
                dp(66),
                Gravity.END | Gravity.CENTER_VERTICAL
        );
        getWindow().addContentView(handle, params);
        handle.bringToFront();
    }

    private TextView createDrawerHandle(String text, boolean compact) {
        TextView handle = new TextView(this);
        handle.setText(text);
        handle.setTextColor(0xffffd98a);
        handle.setTextSize(compact ? 11 : 12);
        handle.setGravity(Gravity.CENTER);
        handle.setPadding(dp(compact ? 2 : 6), dp(3), dp(compact ? 2 : 6), dp(3));
        handle.setClickable(true);
        handle.setFocusable(true);
        handle.setElevation(dp(13));
        handle.setShadowLayer(dp(1), 0, dp(1), Color.BLACK);
        GradientDrawable background = new GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                new int[]{0xf01f3c60, 0xf0122439, 0xf0091220}
        );
        background.setCornerRadius(compact ? dp(9) : dp(10));
        background.setStroke(dp(1), 0xddffd66a);
        handle.setBackground(background);
        return handle;
    }

    private View.OnTouchListener createSwipeHandleListener(
            boolean horizontal,
            boolean negativeOpens,
            BooleanSupplier expandedSupplier,
            BiConsumer<Boolean, Boolean> setter
    ) {
        return new View.OnTouchListener() {
            private float downX;
            private float downY;

            @Override
            public boolean onTouch(View view, MotionEvent event) {
                switch (event.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        downX = event.getX();
                        downY = event.getY();
                        view.setPressed(true);
                        return true;
                    case MotionEvent.ACTION_MOVE:
                        return true;
                    case MotionEvent.ACTION_UP:
                        view.setPressed(false);
                        float dx = event.getX() - downX;
                        float dy = event.getY() - downY;
                        if (horizontal && Math.abs(dx) >= dp(12)) {
                            setter.accept(negativeOpens ? dx < 0 : dx > 0, true);
                        } else if (!horizontal && Math.abs(dy) >= dp(12)) {
                            setter.accept(negativeOpens ? dy < 0 : dy > 0, true);
                        } else {
                            view.performClick();
                            setter.accept(!expandedSupplier.getAsBoolean(), true);
                        }
                        return true;
                    case MotionEvent.ACTION_CANCEL:
                        view.setPressed(false);
                        return true;
                    default:
                        return false;
                }
            }
        };
    }

    private void setBottomNavigationExpanded(boolean expanded, boolean animate) {
        if (bottomNavigation == null || bottomNavigationHandle == null) {
            return;
        }
        bottomNavigationExpanded = expanded;
        bottomNavigation.animate()
                .translationY(expanded ? 0 : dp(52))
                .setDuration(animate ? 180 : 0)
                .start();
        bottomNavigationHandle.setText(expanded ? "收起 ▼" : "功能 ▲");
        bottomNavigationHandle.animate()
                .translationY(expanded ? -dp(52) : 0)
                .setDuration(animate ? 180 : 0)
                .start();
        bottomNavigation.bringToFront();
        bottomNavigationHandle.bringToFront();
    }

    private void setFriendRailExpanded(boolean expanded, boolean animate) {
        if (friendRail == null || friendRailHandle == null) {
            return;
        }
        friendRailExpanded = expanded;
        friendRail.animate()
                .translationX(expanded ? 0 : dp(60))
                .setDuration(animate ? 180 : 0)
                .start();
        friendRailHandle.setText(expanded ? "收\n起" : "社\n交");
        friendRailHandle.animate()
                .translationX(expanded ? -dp(60) : 0)
                .setDuration(animate ? 180 : 0)
                .start();
        friendRail.bringToFront();
        friendRailHandle.bringToFront();
    }

    private void openPanelFromDrawer(String panel, String title) {
        setBottomNavigationExpanded(false, true);
        setFriendRailExpanded(false, true);
        showGamePanel(panel, title);
    }

    private void addMenuButton(
            LinearLayout parent,
            String text,
            View.OnClickListener listener
    ) {
        TextView button = new TextView(this);
        button.setText(text);
        button.setTextColor(0xffffe3a0);
        button.setTextSize(parent.getOrientation() == LinearLayout.VERTICAL ? 12 : 13);
        button.setGravity(Gravity.CENTER);
        button.setPadding(dp(10), dp(5), dp(10), dp(5));
        button.setShadowLayer(dp(1), 0, dp(1), Color.BLACK);
        button.setClickable(true);
        button.setFocusable(true);
        button.setOnClickListener(listener);

        GradientDrawable background = new GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                new int[]{0x9f1d3a5c, 0x9f122539, 0x9f0a1424}
        );
        background.setCornerRadius(dp(5));
        background.setStroke(dp(1), 0x88e2ae52);
        button.setBackground(background);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        );
        if (parent.getOrientation() == LinearLayout.VERTICAL) {
            params.width = dp(52);
            params.setMargins(0, dp(2), 0, dp(2));
        } else {
            params.setMargins(dp(1), 0, dp(1), 0);
        }
        parent.addView(button, params);
    }

    private void showGamePanel(String panel, String title) {
        showGamePanel(panel, title, "");
    }

    private void showGamePanel(String panel, String title, String tab) {
        closeGamePanel();
        FrameLayout overlay = new FrameLayout(this);
        overlay.setBackgroundColor(0x99000000);
        overlay.setClickable(true);

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        GradientDrawable background = new GradientDrawable();
        background.setColor(0xff0d1829);
        background.setCornerRadius(dp(12));
        background.setStroke(dp(2), 0xffd99a3d);
        card.setBackground(background);
        card.setClipToOutline(true);

        WebView webView = new WebView(this);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(true);
        settings.setAllowContentAccess(true);
        settings.setAllowFileAccessFromFileURLs(true);
        settings.setAllowUniversalAccessFromFileURLs(true);
        settings.setUseWideViewPort(true);
        settings.setLoadWithOverviewMode(false);
        settings.setTextZoom(100);
        settings.setSupportZoom(false);
        settings.setBuiltInZoomControls(false);
        settings.setDisplayZoomControls(false);
        settings.setBlockNetworkImage(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE);
        webView.setBackgroundColor(0xff04070d);
        webView.setInitialScale(100);
        webView.setLayerType(View.LAYER_TYPE_HARDWARE, null);
        webView.setOverScrollMode(View.OVER_SCROLL_NEVER);
        webView.setVerticalScrollBarEnabled(false);
        webView.setHorizontalScrollBarEnabled(false);
        webView.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onConsoleMessage(ConsoleMessage message) {
                Log.d(
                        "DldPanelWeb",
                        message.message() + " @" + message.lineNumber()
                                + ":" + message.sourceId()
                );
                return true;
            }
        });
        webView.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, String url) {
                return isExternalPanelNavigation(url);
            }
        });
        webView.addJavascriptInterface(new GamePanelBridge(webView), "DldPanel");
        String panelUrl = "file:///android_asset/game-panel/index.html?panel="
                + Uri.encode(panel);
        if (tab != null && !tab.isEmpty()) {
            panelUrl += "&tab=" + Uri.encode(tab);
        }
        webView.loadUrl(panelUrl);
        card.addView(webView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
        ));

        FrameLayout.LayoutParams cardParams = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
                Gravity.CENTER
        );
        cardParams.setMargins(dp(6), dp(6), dp(6), dp(6));
        overlay.addView(card, cardParams);
        getWindow().addContentView(overlay, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
        ));
        overlay.bringToFront();
        gamePanelOverlay = overlay;
        gamePanelWebView = webView;
    }

    private boolean isExternalPanelNavigation(String url) {
        if (url == null
                || url.startsWith("file:///android_asset/game-panel/")
                || url.startsWith("about:blank")) {
            return false;
        }
        Log.w("DldPanel", "Blocked panel navigation: " + url);
        return true;
    }

    private void closeGamePanel() {
        FrameLayout overlay = gamePanelOverlay;
        gamePanelOverlay = null;
        if (overlay != null && overlay.getParent() instanceof ViewGroup parent) {
            parent.removeView(overlay);
        }
        if (gamePanelWebView != null) {
            gamePanelWebView.stopLoading();
            gamePanelWebView.loadUrl("about:blank");
            gamePanelWebView.clearHistory();
            gamePanelWebView.removeAllViews();
            gamePanelWebView.removeJavascriptInterface("DldPanel");
            gamePanelWebView.destroy();
            gamePanelWebView = null;
        }
    }

    private final class GamePanelBridge {
        private final WebView owner;

        private GamePanelBridge(WebView owner) {
            this.owner = owner;
        }

        @JavascriptInterface
        public String getQq() {
            return cookieValue(getDldCookie(), "newuin");
        }

        @JavascriptInterface
        public void close() {
            runOnUiThread(PlayerActivity.this::closeGamePanel);
        }

        @JavascriptInterface
        public String fetch(String command) {
            return fetchCommand(command);
        }

        @JavascriptInterface
        public void fetchAsync(String requestId, String command) {
            gamePanelExecutor.execute(() -> {
                String response = fetchCommand(command);
                deliverAsyncResponse(requestId, response);
            });
        }

        @JavascriptInterface
        public void buyItemAsync(
                String requestId,
                String itemId,
                String type,
                String quantity
        ) {
            gamePanelExecutor.execute(() -> {
                String response;
                try {
                    if (itemId == null || !itemId.matches("\\d+")
                            || type == null || !type.matches("(3|7|8)")
                            || quantity == null || !quantity.matches("\\d{1,5}")) {
                        throw new IllegalArgumentException("购买参数无效");
                    }
                    int count = Integer.parseInt(quantity);
                    if (count < 1 || count > 10000) {
                        throw new IllegalArgumentException("购买数量无效");
                    }
                    String accessToken = cookieValue(getDldCookie(), "accessToken");
                    String account = cookieValue(getDldCookie(), "newuin");
                    if (accessToken.isEmpty() || account.isEmpty()) {
                        throw new IllegalStateException("登录凭证已失效");
                    }
                    String command = "/cgi-bin/petpk?cmd=buy&selfuin="
                            + Uri.encode(account)
                            + "&id=" + Uri.encode(itemId)
                            + "&type=" + Uri.encode(type)
                            + "&num=" + count
                            + "&token=" + md5Hex(accessToken + "fight");
                    response = fetchCommand(command);
                } catch (RuntimeException error) {
                    String message = error.getMessage() == null
                            ? "购买请求失败"
                            : error.getMessage();
                    response = "{\"result\":\"-10000\",\"msg\":"
                            + JSONObject.quote(message)
                            + "}";
                }
                deliverAsyncResponse(requestId, response);
            });
        }

        @JavascriptInterface
        public void startBattleAsync(String requestId, String command) {
            gamePanelExecutor.execute(() -> {
                String response;
                if (command == null
                        || (!command.startsWith("/cgi-bin/petpk?cmd=fight&")
                        && !command.startsWith(
                                "/cgi-bin/petpk?cmd=towerfight&type=0"
                        ))) {
                    response = "{\"result\":\"-10000\",\"msg\":\"战斗请求无效\"}";
                    deliverAsyncResponse(requestId, response);
                    return;
                }
                try {
                    response = fetchCommand(command);
                    JSONObject data = new JSONObject(response);
                    if ("0".equals(data.optString("result"))) {
                        lastBattleCommand = command;
                        lastBattleResponse = response;
                        final String battleResponse = response;
                        runOnUiThread(() -> {
                            closeGamePanel();
                            nativeCallFlash("setFightData", battleResponse);
                        });
                    }
                } catch (Exception error) {
                    response = "{\"result\":\"-10000\",\"msg\":\"战斗数据无法载入\"}";
                }
                deliverAsyncResponse(requestId, response);
            });
        }

        @JavascriptInterface
        public String getBattleSummary() {
            String response = lastBattleResponse;
            try {
                if (response == null) {
                    return "{\"available\":false,\"msg\":\"暂无最近战斗\"}";
                }
                JSONObject data = new JSONObject(response);
                return new JSONObject()
                        .put("available", true)
                        .put("result", data.optString("result"))
                        .put("msg", data.optString("msg"))
                        .put("repid", data.optString("repid"))
                        .toString();
            } catch (Exception error) {
                return "{\"available\":false,\"msg\":\"战斗数据无法解析\"}";
            }
        }

        @JavascriptInterface
        public void repeatLastBattleAsync(String requestId) {
            gamePanelExecutor.execute(() -> {
                String command = lastBattleCommand;
                if (command == null) {
                    deliverAsyncResponse(
                            requestId,
                            "{\"result\":\"-10000\",\"msg\":\"没有可重复的战斗\"}"
                    );
                    return;
                }
                String response = fetchCommand(command);
                try {
                    JSONObject data = new JSONObject(response);
                    if ("0".equals(data.optString("result"))) {
                        lastBattleResponse = response;
                        final String battleResponse = response;
                        runOnUiThread(() -> {
                            closeGamePanel();
                            nativeCallFlash("setFightData", battleResponse);
                        });
                    }
                } catch (Exception error) {
                    response = "{\"result\":\"-10000\",\"msg\":\"战斗数据无法载入\"}";
                }
                deliverAsyncResponse(requestId, response);
            });
        }

        @JavascriptInterface
        public void refreshCurrencyAsync(String requestId) {
            gamePanelExecutor.execute(() -> {
                String response;
                try {
                    String account = cookieValue(getDldCookie(), "newuin");
                    if (account.isEmpty()) {
                        throw new IllegalStateException("账号信息为空");
                    }
                    String raw = fetchCommand(
                            "/cgi-bin/petpk?cmd=visit&puin="
                                    + Uri.encode(account)
                                    + "&kind=1"
                    );
                    String doudou = extractJsonScalar(raw, "doudou");
                    String doubi = extractJsonScalar(raw, "doubi");
                    String gooseb = extractJsonScalar(raw, "gooseb");
                    if (!doudou.isEmpty()) {
                        nativeCallFlash("setScore", doudou);
                    }
                    if (!doubi.isEmpty()) {
                        nativeCallFlash("setDoubi", doubi);
                    }
                    if (!gooseb.isEmpty()) {
                        nativeCallFlash(
                                "setPetCoin",
                                JSONObject.quote(gooseb)
                        );
                    }
                    response = "{\"result\":\"0\",\"msg\":\"\"}";
                } catch (Exception error) {
                    response = "{\"result\":\"-10000\",\"msg\":\"货币同步失败\"}";
                }
                deliverAsyncResponse(requestId, response);
            });
        }

        private void deliverAsyncResponse(String requestId, String response) {
            runOnUiThread(() -> {
                WebView current = gamePanelWebView;
                if (current == null || current != owner || isFinishing()) {
                    return;
                }
                try {
                    String script = "window.__dldReceive("
                            + JSONObject.quote(requestId)
                            + ","
                            + JSONObject.quote(response)
                            + ");";
                    owner.evaluateJavascript(script, null);
                } catch (RuntimeException error) {
                    Log.w("DldPanel", "Unable to deliver panel response", error);
                }
            });
        }

        private String fetchCommand(String command) {
            if (command == null || !command.startsWith("/cgi-bin/petpk?")) {
                return "{\"result\":\"-10000\",\"msg\":\"请求地址无效\"}";
            }
            String cookie = getDldCookie();
            if (cookie == null || cookie.isEmpty()) {
                return "{\"result\":\"-10000\",\"msg\":\"Cookie 为空，请重新登录\"}";
            }
            HttpURLConnection connection = null;
            try {
                connection = (HttpURLConnection) new URL(
                        "https://fight.pet.qq.com" + command
                ).openConnection();
                connection.setConnectTimeout(10000);
                connection.setReadTimeout(20000);
                connection.setRequestProperty("Cookie", getDldCookie()
                        + "; chrometag=1; wherefrom=31; frompage=1");
                connection.setRequestProperty(
                        "Referer",
                        "https://fight.pet.qq.com/newindex.html"
                );
                connection.setRequestProperty(
                        "User-Agent",
                        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                                + "AppleWebKit/537.36 (KHTML, like Gecko) "
                                + "Chrome/144.0.0.0 Safari/537.36"
                );
                try (InputStream input = connection.getInputStream();
                     ByteArrayOutputStream output = new ByteArrayOutputStream()) {
                    byte[] buffer = new byte[16 * 1024];
                    int count;
                    while ((count = input.read(buffer)) != -1) {
                        output.write(buffer, 0, count);
                    }
                    return output.toString(Charset.forName("GBK").name());
                }
            } catch (Exception error) {
                Log.e(
                        "DldPanel",
                        "Panel request failed: " + error.getClass().getSimpleName()
                );
                return "{\"result\":\"-10000\",\"msg\":\"数据读取失败，请检查网络\"}";
            } finally {
                if (connection != null) {
                    connection.disconnect();
                }
            }
        }
    }

    private static String cookieValue(String cookie, String name) {
        if (cookie == null) {
            return "";
        }
        for (String item : cookie.split(";")) {
            String trimmed = item.trim();
            String prefix = name + "=";
            if (trimmed.startsWith(prefix)) {
                return trimmed.substring(prefix.length());
            }
        }
        return "";
    }

    private static String extractJsonScalar(String json, String field) {
        if (json == null || field == null) {
            return "";
        }
        Matcher matcher = Pattern.compile(
                "\"" + Pattern.quote(field) + "\"\\s*:\\s*\"?(-?\\d+(?:\\.\\d+)?)\"?"
        ).matcher(json);
        return matcher.find() ? matcher.group(1) : "";
    }

    private static String md5Hex(String value) {
        try {
            MessageDigest digest = MessageDigest.getInstance("MD5");
            byte[] bytes = digest.digest(value.getBytes(StandardCharsets.UTF_8));
            StringBuilder result = new StringBuilder(bytes.length * 2);
            for (byte item : bytes) {
                result.append(String.format("%02x", item & 0xff));
            }
            return result.toString();
        } catch (Exception error) {
            throw new IllegalStateException("Unable to sign purchase request", error);
        }
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    @SuppressWarnings("unused")
    private String getDldCookie() {
        return getIntent().getStringExtra("dldCookie");
    }

    @SuppressWarnings("unused")
    private String getSwfUri() {
        String uri = getIntent().getDataString();
        if (uri == null || uri.isEmpty()) {
            uri = "https://fightimg.pet.qq.com/swf/gres/main/PetFunFight-v10.27.swf";
        }
        return uri;
    }

    @SuppressWarnings("unused")
    private void openWebPanel(String expression, String label, String pageUrl) {
        String panel = panelForExpression(expression);
        if (panel.isEmpty()) {
            panel = panelForPage(pageUrl);
        }
        if (!panel.isEmpty()) {
            String resolved = panel;
            runOnUiThread(() -> showGamePanelResolved(resolved, label));
            return;
        }
        runOnUiThread(() -> showGamePanel("unsupported", label));
    }

    private void showGamePanelResolved(String panel, String label) {
        int separator = panel.indexOf(':');
        if (separator < 0) {
            showGamePanel(panel, label);
            return;
        }
        showGamePanel(
                panel.substring(0, separator),
                label,
                panel.substring(separator + 1)
        );
    }

    private String panelForExpression(String expression) {
        if (expression == null) {
            return "";
        }
        String normalized = expression.toLowerCase(Locale.ROOT);
        if (normalized.contains("calender")
                || normalized.contains("calendar")
                || normalized.contains("huangli")
                || normalized.contains("dailygift")
                || normalized.contains("liveness")
                || normalized.contains("callback")) {
            return "calendar";
        }
        if (normalized.contains("mustdone")
                || normalized.contains("dailytask")) {
            return "daily_task";
        }
        if (normalized.contains("showtask")
                || normalized.contains("task.init")
                || normalized.contains("renwu")
                || normalized.contains("task")) {
            return "task";
        }
        if (expression.equals("fightagain")) return "battle_again";
        if (expression.equals("fightmsg")) return "battle_result";
        if (expression.equals("savereplay")) return "battle_replay";
        if (expression.startsWith("HF.setinfo")) return "character";
        if (expression.startsWith("openvip")) return "vip";
        if (expression.startsWith("fightbuy(3108")
                || expression.startsWith("fightbuy(3109")
                || expression.startsWith("fightbuy(3110")
                || expression.startsWith("fightbuy(3112")) {
            return "vip";
        }
        if (expression.startsWith("shop.init")) return "shop";
        if (expression.startsWith("bag.init")) return "bag";
        if (expression.startsWith("HF.weaponup")) return "upgrade:strengthen";
        if (expression.startsWith("WeaponWake.init")) return "upgrade:awaken";
        if (expression.startsWith("HF.weaponsoul")) return "upgrade:soul";
        if (expression.startsWith("fightsoul.init")) return "upgrade:soulup";
        if (expression.startsWith("WeaponCharged.init")) return "upgrade:charged";
        if (expression.startsWith("Astrolabe.loadastrolabe")) return "upgrade:astrolabe";
        if (expression.startsWith("Astrolabe.loadstonedate")) return "upgrade:starlight";
        if (expression.startsWith("jinmai.init")) return "meridian";
        if (expression.startsWith("mercenary.")) return "mercenary";
        if (expression.startsWith("tower.show")) return "tower";
        if (expression.startsWith("HF.clickfaction")) return "faction";
        if (expression.startsWith("HF.ranking")) return "ranking";
        if (expression.startsWith("FightWorld.init")) return "world";
        if (expression.startsWith("showfriend(2)")) return "faction_friends";
        if (expression.startsWith("showfriend(3)")) return "fight_friends";
        if (expression.startsWith("showfriend")) return "friends";
        if (expression.startsWith("friend.load") || expression.startsWith("friend.show")) {
            return "friends";
        }
        if (expression.startsWith("HF.loadfactionfriend")) return "faction_friends";
        if (expression.startsWith("HF.showfightfriend")) return "fight_friends";
        return "";
    }

    private String panelForPage(String pageUrl) {
        if (pageUrl == null) {
            return "";
        }
        String url = pageUrl.toLowerCase();
        if (url.contains("vip.html")
                || url.contains("buy.html?id=3108")
                || url.contains("buy.html?id=3109")
                || url.contains("buy.html?id=3110")
                || url.contains("buy.html?id=3112")) {
            return "vip";
        }
        if (url.contains("calender")
                || url.contains("calendar")
                || url.contains("huangli")
                || url.contains("dailygift")
                || url.contains("liveness")
                || url.contains("callback")) {
            return "calendar";
        }
        if (url.contains("mustdone") || url.contains("dailytask")) {
            return "daily_task";
        }
        if (url.contains("cmd=task") || url.contains("showtask")) return "task";
        if (url.contains("addfriend")) return "friends";
        if (url.contains("creatbp") || url.contains("faccontrol")) return "faction";
        if (url.contains("showjingmai")) return "meridian";
        if (url.contains("showyongbing")) return "mercenary";
        if (url.contains("addfriend") || url.contains("friend")) return "friends";
        return "";
    }

    @SuppressWarnings("unused")
    private byte[] getCompatAlibabaRegularBytes() {
        return null;
    }

    @SuppressWarnings("unused")
    private byte[] getCompatAlibabaBoldBytes() {
        return null;
    }

    @SuppressWarnings("unused")
    private byte[] getSwfBytes() {
        // Private test builds can provide the patched music-loop SWF without
        // tracking the copyrighted game asset in the public Git repository.
        byte[] bundled = readAsset("PetFunFight-music-loop.swf");
        return bundled != null && bundled.length > 0 ? bundled : null;
    }

    @SuppressWarnings("unused")
    private byte[] getCompatFontBytes() {
        return readAsset("fonts/NotoSansCJKsc-Regular.otf");
    }

    @SuppressWarnings("unused")
    private byte[] getCompatSerifFontBytes() {
        return readAsset("fonts/NotoSerifCJKsc-Regular.otf");
    }

    private byte[] readAsset(String path) {
        try (InputStream input =
                     getAssets().open(path);
             ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[64 * 1024];
            int count;
            while ((count = input.read(buffer)) != -1) {
                output.write(buffer, 0, count);
            }
            return output.toByteArray();
        } catch (Exception error) {
            return null;
        }
    }

    @SuppressWarnings("unused")
    private String getTraceOutput() {
        return new File(getFilesDir(), "ruffle-trace.log").getAbsolutePath();
    }

    @SuppressWarnings("unused")
    private String getAndroidDataStorageDir() {
        File directory = new File(getFilesDir(), "ruffle/shared_objects");
        if (!directory.exists()) {
            directory.mkdirs();
        }
        return directory.getAbsolutePath();
    }

    @SuppressWarnings("unused")
    private int[] getLocInWindow() {
        int[] location = new int[2];
        SurfaceView surface = mSurfaceView;
        if (surface != null) {
            surface.getLocationInWindow(location);
        }
        return location;
    }

    @SuppressWarnings("unused")
    private int getSurfaceWidth() {
        return mSurfaceView == null ? 0 : mSurfaceView.getWidth();
    }

    @SuppressWarnings("unused")
    private int getSurfaceHeight() {
        return mSurfaceView == null ? 0 : mSurfaceView.getHeight();
    }

    @SuppressWarnings("unused")
    private void showContextMenu(String[] items) {
        if (items.length > 0) {
            Toast.makeText(this, items[items.length - 1], Toast.LENGTH_SHORT).show();
        }
    }
}
