package rs.ruffle;

import android.app.Activity;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.os.Build;
import android.os.Bundle;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.net.Uri;
import android.util.Log;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.GridLayout;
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
    private FrameLayout functionDock;
    private FrameLayout functionSheet;
    private int functionTileWidth;
    private static boolean webViewDataDirectoryConfigured;
    private final ExecutorService gamePanelExecutor = Executors.newSingleThreadExecutor();
    private AudioManager audioManager;
    private AudioFocusRequest audioFocusRequest;
    private boolean hasAudioFocus;
    private boolean surfaceBudgetApplied;
    private final Runnable revealGameShell = () -> setGameShellVisible(true, true);
    private volatile String lastBattleCommand;
    private volatile String lastBattleResponse;
    private TextView replayExitButton;

    public interface CrashCallback {
        void onCrash(String message);
    }

    private static native void nativeInit(CrashCallback callback);
    private native void nativeCallFlash(String functionName, String json);
    private native void nativePlayReplay(String recordJson, String replayId);
    private native void nativeExitReplay();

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
        if (functionSheet != null) {
            closeFunctionSheet();
            return;
        }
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
        closeFunctionSheet();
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
        addFunctionDock();
        addReplayExitButton();
        setGameShellVisible(false, false);
        View anchor = mSurfaceView != null ? mSurfaceView : getWindow().getDecorView();
        anchor.postDelayed(revealGameShell, GAME_SHELL_REVEAL_DELAY_MS);
        if (getIntent().getBooleanExtra("openReplayPanel", false)) {
            anchor.postDelayed(() -> {
                if (!isFinishing() && gamePanelWebView == null) {
                    showGamePanel("replay", "\u6218\u6597\u56DE\u653E");
                }
            }, GAME_SHELL_REVEAL_DELAY_MS + 900L);
        }
    }

    private void addReplayExitButton() {
        TextView button = new TextView(this);
        button.setText("\u9000\u51FA\u56DE\u653E");
        button.setTextColor(0xffffe3a0);
        button.setTextSize(13);
        button.setTypeface(Typeface.DEFAULT_BOLD);
        button.setGravity(Gravity.CENTER);
        GradientDrawable background = new GradientDrawable();
        background.setCornerRadius(dp(22));
        background.setColor(0xe6192c47);
        background.setStroke(dp(1), 0xccffd166);
        button.setBackground(background);
        button.setPadding(dp(18), dp(10), dp(18), dp(10));
        button.setElevation(dp(12));
        button.setClickable(true);
        button.setFocusable(true);
        button.setVisibility(View.GONE);
        button.setOnClickListener(view -> {
            hideReplayExitButton();
            nativeExitReplay();
        });
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.END
        );
        params.setMargins(0, dp(18), dp(14), 0);
        getWindow().addContentView(button, params);
        button.bringToFront();
        replayExitButton = button;
    }

    private void showReplayExitButton() {
        TextView button = replayExitButton;
        if (button == null) {
            return;
        }
        button.setVisibility(View.VISIBLE);
        button.bringToFront();
        button.animate().cancel();
        button.setAlpha(0f);
        button.animate().alpha(1f).setDuration(180L).start();
    }

    private void hideReplayExitButton() {
        TextView button = replayExitButton;
        if (button != null) {
            button.animate().cancel();
            button.setVisibility(View.GONE);
        }
    }

    private void setGameShellVisible(boolean visible, boolean animate) {
        View[] shellViews = {functionDock};
        for (View view : shellViews) {
            if (view == null) {
                continue;
            }
            view.animate().cancel();
            if (!visible) {
                view.removeCallbacks(fadeFunctionDock);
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
                        .withEndAction(this::resetFunctionDockIdle)
                        .start();
            } else {
                resetFunctionDockIdle();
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

    private void addFunctionDock() {
        FrameLayout dock = new FrameLayout(this);
        functionDock = dock;
        dock.setBackground(functionDockBackground());
        dock.setElevation(dp(12));
        dock.setClickable(true);
        dock.setFocusable(true);
        dock.setContentDescription("\u529F\u80FD");
        dock.addView(new DockIconView(), new FrameLayout.LayoutParams(
                dp(22),
                dp(22),
                Gravity.CENTER
        ));
        dock.setOnClickListener(view -> showFunctionSheet());
        dock.setOnTouchListener((view, event) -> {
            if (event.getActionMasked() == MotionEvent.ACTION_DOWN) {
                resetFunctionDockIdle();
            }
            return false;
        });
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                dp(54),
                dp(54),
                Gravity.BOTTOM | Gravity.END
        );
        params.setMargins(0, 0, dp(16), dp(18));
        getWindow().addContentView(dock, params);
        dock.bringToFront();
    }

    private Drawable functionDockBackground() {
        GradientDrawable normal = new GradientDrawable();
        normal.setShape(GradientDrawable.OVAL);
        normal.setColor(0xd90b1626);
        normal.setStroke(dp(1), 0x99ffd166);
        GradientDrawable pressed = new GradientDrawable();
        pressed.setShape(GradientDrawable.OVAL);
        pressed.setColor(0xf0182c47);
        pressed.setStroke(dp(1), 0xddffd166);
        StateListDrawable states = new StateListDrawable();
        states.addState(new int[]{android.R.attr.state_pressed}, pressed);
        states.addState(new int[]{}, normal);
        return states;
    }

    private final Runnable fadeFunctionDock = () -> {
        if (functionDock != null && functionSheet == null) {
            functionDock.animate().alpha(0.45f).setDuration(320L).start();
        }
    };

    private void resetFunctionDockIdle() {
        FrameLayout dock = functionDock;
        if (dock == null) {
            return;
        }
        dock.removeCallbacks(fadeFunctionDock);
        dock.animate().cancel();
        dock.setAlpha(1f);
        dock.postDelayed(fadeFunctionDock, 3200L);
    }

    private void showFunctionSheet() {
        if (functionSheet != null) {
            closeFunctionSheet();
            return;
        }
        int screenWidth = getResources().getDisplayMetrics().widthPixels;
        int sheetWidth = Math.min(screenWidth - dp(10), dp(560));
        int columns = sheetWidth >= dp(500) ? 6 : 4;
        functionTileWidth = (sheetWidth - dp(24)) / columns - dp(6);

        FrameLayout overlay = new FrameLayout(this);
        functionSheet = overlay;
        overlay.setClickable(true);
        overlay.setBackgroundColor(0x73000000);
        overlay.setAlpha(0f);
        overlay.setOnClickListener(view -> closeFunctionSheet());

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setClickable(true);
        card.setPadding(dp(12), dp(6), dp(12), dp(16));
        GradientDrawable background = new GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                new int[]{0xf516283f, 0xf50b1626}
        );
        background.setCornerRadii(new float[]{
                dp(18), dp(18), dp(18), dp(18), 0, 0, 0, 0
        });
        background.setStroke(dp(1), 0x66ffd166);
        card.setBackground(background);
        card.setElevation(dp(16));

        View grabber = new View(this);
        GradientDrawable grabberBackground = new GradientDrawable();
        grabberBackground.setColor(0x66ffd166);
        grabberBackground.setCornerRadius(dp(2));
        grabber.setBackground(grabberBackground);
        LinearLayout.LayoutParams grabberParams = new LinearLayout.LayoutParams(dp(36), dp(4));
        grabberParams.gravity = Gravity.CENTER_HORIZONTAL;
        grabberParams.topMargin = dp(2);
        card.addView(grabber, grabberParams);

        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(4), dp(4), 0, dp(2));
        TextView title = new TextView(this);
        title.setText("\u529F\u80FD");
        title.setTextColor(0xffffe287);
        title.setTextSize(14);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setLetterSpacing(0.14f);
        header.addView(title, new LinearLayout.LayoutParams(
                0,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                1f
        ));
        TextView close = new TextView(this);
        close.setText("\u2715");
        close.setTextColor(0xffd8b98f);
        close.setTextSize(14);
        close.setGravity(Gravity.CENTER);
        close.setPadding(dp(12), dp(4), dp(12), dp(4));
        close.setOnClickListener(view -> closeFunctionSheet());
        header.addView(close);
        card.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        GridLayout grid = new GridLayout(this);
        grid.setColumnCount(columns);
        String[][] items = {
                {"\uD83C\uDFE0", "\u8FD4\u56DE\u52A9\u624B", ""},
                {"\uD83D\uDC64", "\u89D2\u8272", "character"},
                {"\uD83D\uDED2", "\u5546\u5E97", "shop"},
                {"\uD83C\uDF92", "\u80CC\u5305", "bag"},
                {"\uD83D\uDCC5", "\u9EC4\u5386", "calendar"},
                {"\u2705", "\u5FC5\u505A", "daily_task"},
                {"\uD83D\uDCCB", "\u4EFB\u52A1", "task"},
                {"\u2694\uFE0F", "\u80FD\u529B\u5F3A\u5316", "upgrade"},
                {"\uD83C\uDF00", "\u7ECF\u8109", "meridian"},
                {"\uD83D\uDEE1\uFE0F", "\u4F63\u5175", "mercenary"},
                {"\uD83D\uDDFC", "\u6597\u795E\u5854", "tower"},
                {"\uD83C\uDFEF", "\u5E2E\u6D3E", "faction"},
                {"\uD83C\uDFC6", "\u6392\u884C", "ranking"},
                {"\uD83C\uDF0A", "\u4E50\u6597\u6C5F\u6E56", "world"},
                {"\uD83D\uDC65", "\u597D\u53CB", "friends"},
                {"\uD83E\uDD1D", "\u5E2E\u53CB", "faction_friends"},
                {"\uD83E\uDD4A", "\u6597\u53CB", "fight_friends"},
                {"\uD83C\uDFAC", "\u6218\u6597\u56DE\u653E", "replay"}
        };
        for (String[] item : items) {
            String panel = item[2];
            String label = item[1];
            addFunctionTile(grid, item[0], label, view -> {
                if (panel.isEmpty()) {
                    closeFunctionSheet();
                    finish();
                } else {
                    openPanelFromSheet(panel, label);
                }
            });
        }
        card.addView(grid, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        overlay.addView(card, new FrameLayout.LayoutParams(
                sheetWidth,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL
        ));
        getWindow().addContentView(overlay, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));
        overlay.bringToFront();
        overlay.animate().alpha(1f).setDuration(180L).start();
        card.post(() -> {
            card.setTranslationY(card.getHeight());
            card.animate().translationY(0f).setDuration(200L).start();
        });
        resetFunctionDockIdle();
    }

    private void addFunctionTile(
            GridLayout grid,
            String icon,
            String label,
            View.OnClickListener listener
    ) {
        LinearLayout tile = new LinearLayout(this);
        tile.setOrientation(LinearLayout.VERTICAL);
        tile.setGravity(Gravity.CENTER);
        tile.setBackground(functionTileBackground());
        tile.setClickable(true);
        tile.setFocusable(true);
        tile.setOnClickListener(listener);

        TextView iconView = new TextView(this);
        iconView.setText(icon);
        iconView.setTextSize(19);
        iconView.setGravity(Gravity.CENTER);
        iconView.setIncludeFontPadding(false);
        tile.addView(iconView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        ));

        TextView labelView = new TextView(this);
        labelView.setText(label);
        labelView.setTextColor(0xffffe3a0);
        labelView.setTextSize(12);
        labelView.setGravity(Gravity.CENTER);
        labelView.setSingleLine(true);
        LinearLayout.LayoutParams labelParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        );
        labelParams.topMargin = dp(3);
        tile.addView(labelView, labelParams);

        GridLayout.LayoutParams params = new GridLayout.LayoutParams();
        params.width = functionTileWidth;
        params.height = dp(68);
        params.setMargins(dp(3), dp(3), dp(3), dp(3));
        grid.addView(tile, params);
    }

    private Drawable functionTileBackground() {
        GradientDrawable normal = new GradientDrawable();
        normal.setColor(0x14ffffff);
        normal.setCornerRadius(dp(10));
        normal.setStroke(dp(1), 0x26ffd166);
        GradientDrawable pressed = new GradientDrawable();
        pressed.setColor(0x33ffd166);
        pressed.setCornerRadius(dp(10));
        pressed.setStroke(dp(1), 0x99ffd166);
        StateListDrawable states = new StateListDrawable();
        states.addState(new int[]{android.R.attr.state_pressed}, pressed);
        states.addState(new int[]{}, normal);
        return states;
    }

    private void closeFunctionSheet() {
        FrameLayout overlay = functionSheet;
        if (overlay == null) {
            return;
        }
        functionSheet = null;
        overlay.animate().cancel();
        overlay.setOnClickListener(null);
        overlay.animate().alpha(0f).setDuration(150L).withEndAction(() -> {
            if (overlay.getParent() instanceof ViewGroup parent) {
                parent.removeView(overlay);
            }
        }).start();
        if (overlay.getChildCount() > 0) {
            View card = overlay.getChildAt(0);
            card.animate().translationY(card.getHeight()).setDuration(150L).start();
        }
        resetFunctionDockIdle();
    }

    private void openPanelFromSheet(String panel, String title) {
        closeFunctionSheet();
        showGamePanel(panel, title);
    }

    private final class DockIconView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF rect = new RectF();

        private DockIconView() {
            super(PlayerActivity.this);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            int width = getWidth();
            int height = getHeight();
            if (width <= 0 || height <= 0) {
                return;
            }
            float cellX = width / 3f;
            float cellY = height / 3f;
            float size = Math.min(cellX, cellY) * 0.52f;
            float gapX = (cellX - size) / 2f;
            float gapY = (cellY - size) / 2f;
            paint.setColor(0xffffd98a);
            for (int row = 0; row < 3; row++) {
                for (int col = 0; col < 3; col++) {
                    float left = col * cellX + gapX;
                    float top = row * cellY + gapY;
                    rect.set(left, top, left + size, top + size);
                    canvas.drawRoundRect(rect, size * 0.3f, size * 0.3f, paint);
                }
            }
        }
    }

    private void showGamePanel(String panel, String title) {
        showGamePanel(panel, title, "");
    }

    private void showGamePanel(String panel, String title, String tab) {
        showGamePanel(panel, title, tab, "");
    }

    private void showGamePanel(String panel, String title, String tab, String path) {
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
        if (path != null && !path.isEmpty()) {
            panelUrl += "&path=" + Uri.encode(path);
            if (title != null && !title.isEmpty()) {
                panelUrl += "&title=" + Uri.encode(title);
            }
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
        public void playReplayAsync(
                String requestId,
                String replayId,
                String kind,
                String ta
        ) {
            gamePanelExecutor.execute(() -> {
                String response;
                try {
                    if (replayId == null
                            || !replayId.matches("[A-Za-z0-9_\\-]{3,160}")) {
                        throw new IllegalArgumentException("回放编号无效");
                    }
                    String record = resolveReplayRecord(replayId, kind, ta);
                    final String recordJson = record;
                    final String id = replayId;
                    runOnUiThread(() -> {
                        if (isFinishing()) {
                            return;
                        }
                        // 先把结果回传给面板脚本，稍后再关闭面板并启动回放，
                        // 否则 WebView 被销毁后 JS 的 Promise 拿不到响应。
                        deliverAsyncResponse(requestId, "{\"result\":\"0\"}");
                        getWindow().getDecorView().postDelayed(() -> {
                            if (isFinishing()) {
                                return;
                            }
                            closeGamePanel();
                            showReplayExitButton();
                            nativePlayReplay(recordJson, id);
                        }, 240L);
                    });
                    return;
                } catch (RuntimeException error) {
                    String message = error.getMessage() == null
                            ? "回放读取失败"
                            : error.getMessage();
                    response = "{\"result\":\"-10000\",\"msg\":"
                            + JSONObject.quote(message)
                            + "}";
                }
                deliverAsyncResponse(requestId, response);
            });
        }

        private String resolveReplayRecord(String replayId, String kind, String ta) {
            String[] endpoints = replayEndpointsFor(kind, ta);
            String lastMessage = "";
            for (String endpoint : endpoints) {
                for (int attempt = 0; attempt < 4; attempt++) {
                    String raw = fetchCommand(replayEndpointUrl(endpoint, replayId));
                    JSONObject data;
                    try {
                        data = new JSONObject(raw);
                    } catch (Exception error) {
                        lastMessage = "回放数据解析失败";
                        break;
                    }
                    String result = data.optString("result", "");
                    String message = data.optString("msg", "");
                    if ("0".equals(result)) {
                        String record = data.optString("string", "");
                        if (!record.isEmpty() && !"null".equals(record)) {
                            // 官方 replay.html 将整个 viewother 响应对象传给 goToFight。
                            return data.toString();
                        }
                        lastMessage = "回放数据为空";
                        break;
                    }
                    if ("-2".equals(result)
                            || message.contains("繁忙")) {
                        lastMessage = "服务器繁忙，请稍后再试";
                        sleepQuietly(450L * (attempt + 1));
                        continue;
                    }
                    if (message.contains("Cookie") || message.contains("登录")) {
                        throw new IllegalStateException(message);
                    }
                    if (!message.isEmpty()) {
                        lastMessage = message;
                    }
                    break;
                }
            }
            if (lastMessage.isEmpty()) {
                lastMessage = "回放不存在或已过期";
            }
            throw new IllegalStateException(lastMessage);
        }

        private void sleepQuietly(long millis) {
            try {
                Thread.sleep(millis);
            } catch (InterruptedException error) {
                Thread.currentThread().interrupt();
            }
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

    private static String[] replayEndpointsFor(String kind, String ta) {
        String category = kind == null ? "" : kind;
        String t = ta == null ? "" : ta;
        if ("saved".equals(category)) {
            return new String[]{"viewother"};
        }
        if ("ledou".equals(category)) {
            // 乐斗记录的【观看】走 petproview -> cmd=viewfight&id=。
            return new String[]{"viewfight"};
        }
        if ("match".equals(category)) {
            // 赛事/夫妻走 couplefight&subtype=6&id=。
            return new String[]{"couple", "viewother"};
        }
        if ("toprep".equals(category) || "bracket".equals(category)) {
            return new String[]{"toprep", "viewother"};
        }
        if ("wulin".equals(category)) {
            // 武林大会动态的录像官方一律走 showwulinrep&id=。
            return new String[]{"wulinrep", "viewother"};
        }
        if ("couple".equals(category)) {
            return new String[]{"couple", "wulinrep", "viewother"};
        }
        if ("ascend".equals(category)) {
            return new String[]{"ascend", "viewother"};
        }
        if ("dream".equals(category)) {
            return new String[]{"dream", "viewother"};
        }
        if ("abyss".equals(category)) {
            return new String[]{"abyss", "viewother"};
        }
        if ("knight".equals(category)) {
            return new String[]{"knight", "viewother"};
        }
        if ("throne".equals(category)) {
            return new String[]{"throne", "viewother"};
        }
        if ("38".equals(t) || "39".equals(t)) {
            return new String[]{"ascend", "viewother", "wulinrep"};
        }
        if ("40".equals(t)) {
            return new String[]{"abyss", "viewother", "wulinrep"};
        }
        if ("34".equals(t)) {
            return new String[]{"dream", "viewother", "wulinrep"};
        }
        if ("4".equals(t) || "5".equals(t)) {
            return new String[]{"wulinrep", "viewother"};
        }
        return new String[]{"viewother", "wulinrep"};
    }

    private static String replayEndpointUrl(String endpoint, String replayId) {
        String id = Uri.encode(replayId);
        switch (endpoint) {
            case "wulinrep":
                return "/cgi-bin/petpk?cmd=showwulinrep&id=" + id;
            case "toprep":
                return "/cgi-bin/petpk?cmd=viewtoprep&id=" + id;
            case "ascend":
                return "/cgi-bin/petpk?cmd=ascendheaven&op=view_my_replay&id=" + id;
            case "dream":
                return "/cgi-bin/petpk?cmd=jianghudream&op=view_my_replay&id=" + id;
            case "abyss":
                return "/cgi-bin/petpk?cmd=abyss_tide&op=view_my_replay&id=" + id;
            case "knight":
                return "/cgi-bin/petpk?cmd=knightfight&op=view_replay&id=" + id;
            case "throne":
                return "/cgi-bin/petpk?cmd=thronesbattle&op=showreplay&repid=" + id;
            case "couple":
                return "/cgi-bin/petpk?cmd=couplefight&subtype=6&id=" + id;
            case "viewfight":
                return "/cgi-bin/petpk?cmd=viewfight&id=" + id;
            case "viewother":
            default:
                return "/cgi-bin/petpk?cmd=viewother&id=" + id;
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
        Log.w(
                "DldPanel",
                "Unresolved web panel: expression=" + expression
                        + " label=" + label + " page=" + pageUrl
        );
        runOnUiThread(() -> showGamePanel("unsupported", label));
    }

    private void showGamePanelResolved(String panel, String label) {
        if (panel.startsWith("dynamic:")) {
            showGamePanel("dynamic", label, "", panel.substring("dynamic:".length()));
            return;
        }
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
        if (url.contains("buydoudou") || url.contains("chongdoudou")) {
            return "dynamic:/cgi-bin/petpk?cmd=monthcard";
        }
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
        return readAsset("fonts/AlibabaPuHuiTi-3-55-Regular.ttf");
    }

    @SuppressWarnings("unused")
    private byte[] getCompatAlibabaBoldBytes() {
        return readAsset("fonts/AlibabaPuHuiTi-3-85-Bold.ttf");
    }

    @SuppressWarnings("unused")
    private byte[] getSwfBytes() {
        return readAsset("PetFunFight-music-loop.swf");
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
