mod audio;
mod custom_event;
mod dld_bridge;
mod java;
mod keycodes;
mod navigator;
mod trace;

use custom_event::RuffleEvent;

use jni::{
    errors::ThrowRuntimeExAndDefault,
    jni_sig, jni_str,
    objects::{JObject, JString},
    sys::{self, jint, jobject},
    Env, EnvUnowned, JavaVM,
};
use keycodes::{android_key_event_to_ruffle_key_descriptor, key_tag_to_key_descriptor};
use std::any::Any;
use std::rc::Rc;
use std::sync::mpsc::Sender;
use std::sync::{mpsc, MutexGuard};
use std::time::Duration;
use std::{
    panic,
    sync::{Arc, Mutex},
    thread,
    time::Instant,
};
use wgpu::rwh::{AndroidDisplayHandle, HasWindowHandle, RawDisplayHandle};

use android_activity::input::{InputEvent, KeyAction, MotionAction};
use android_activity::{AndroidApp, AndroidAppWaker, InputStatus, MainEvent, PollEvent};
use backtrace::Backtrace;
use jni::objects::JClass;

use audio::AAudioAudioBackend;
use url::Url;

use ruffle_common::duration::FloatDuration;
use ruffle_core::{
    backend::{navigator::OwnedFuture, ui::FontDefinition},
    events::{LogicalKey, MouseButton, PlayerEvent},
    font::{DefaultFont, FontFileData},
    tag_utils::SwfMovieData,
    Player, PlayerBuilder, ViewportDimensions,
};
use ruffle_frontend_utils::backends::storage::DiskStorageBackend;
use ruffle_frontend_utils::content::PlayingContent;
use ruffle_frontend_utils::{
    backends::navigator::{ExternalNavigatorBackend, FutureSpawner},
    content::ContentDescriptor,
};

use crate::navigator::AndroidNavigatorInterface;
use crate::trace::FileLogBackend;
use dld_bridge::DldExternalInterface;
use java::JavaInterface;
use ruffle_render_wgpu::{backend::WgpuRenderBackend, target::SwapChainTarget};

/// A unique identifier for a given `Player` instance.
/// Used to track which player any currently executing future is bound to.
#[derive(Copy, Clone, Eq, PartialEq)]
struct PlayerId(i64);

impl PlayerId {
    fn new() -> Self {
        use std::sync::atomic::{AtomicI64, Ordering};

        static NEXT: AtomicI64 = AtomicI64::new(0);
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        assert!(id >= 0, "PlayerId overflowed!");
        Self(id)
    }
}

/// A `Player`-bound future that is currently running.
pub struct PlayerRunnable(async_task::Runnable<PlayerId>);

/// Represents a current Player and any associated state with that player,
/// which may be lost when this Player is closed (dropped)
struct ActivePlayer {
    id: PlayerId,
    player: Arc<Mutex<Player>>,
}

/// A root-movie reload waiting for the old Player's last `Arc` owner (usually
/// in-flight loader futures) to go away before the old renderer/EGL surface is
/// dropped and a brand-new Player is built on the same window.
struct PendingReplace {
    replay: bool,
    started: Instant,
    last_log: Instant,
    stopped: bool,
}

#[derive(Clone)]
pub struct EventSender {
    sender: Sender<RuffleEvent>,
    waker: AndroidAppWaker,
}

impl EventSender {
    pub fn send(&self, event: RuffleEvent) {
        if self.sender.send(event).is_ok() {
            self.waker.wake();
        }
    }
}

/// A bare-bones executor that schedules tasks on the winit event loop.
struct AndroidExecutor {
    event_loop: EventSender,
    player_id: PlayerId,
}

impl<E: std::error::Error + 'static> FutureSpawner<E> for AndroidExecutor {
    fn spawn(&self, future: OwnedFuture<(), E>) {
        // Discard any errors.
        let future = async {
            if let Err(e) = future.await {
                tracing::error!("Async error: {}", e);
            }
        };

        let event_loop = self.event_loop.clone();
        let scheduler = move |task| {
            let event = RuffleEvent::TaskPoll(PlayerRunnable(task));
            event_loop.send(event)
        };

        let (runnable, task) = async_task::Builder::new()
            .metadata(self.player_id)
            .spawn_local(|_| future, scheduler);

        // The future should run in the background.
        task.detach();
        // Immediately schedule the future to be polled for the first time.
        runnable.schedule();
    }
}

#[tokio::main]
async fn run(app: AndroidApp) {
    let mut last_frame_time = Instant::now();
    let mut next_frame_time = Some(Instant::now());
    let mut quit = false;
    let (sender, receiver) = mpsc::channel::<RuffleEvent>();
    let mut native_window: Option<ndk::native_window::NativeWindow> = None;
    let mut playerbox: Option<ActivePlayer> = None;
    let mut pending_replace: Option<PendingReplace> = None;
    let mut pending_fallback_token: Option<u64> = None;
    let sender = EventSender {
        sender,
        waker: app.create_waker(),
    };

    log::info!("Starting event loop...");
    let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr() as *mut sys::JavaVM) };
    // This is a global reference, so it can only be borrowed, not wrapped as a local one.
    let activity_raw = app.activity_as_ptr() as jobject;

    let (trace_output, android_storage_dir, dld_cookie) = vm
        .attach_current_thread(|env| -> jni::errors::Result<_> {
            let activity = unsafe { env.as_cast_raw::<JObject>(&activity_raw) }?;
            let trace_output = JavaInterface::get_trace_output(env, &activity);
            let android_storage_dir = JavaInterface::get_android_data_storage_dir(env, &activity);
            let dld_cookie = JavaInterface::get_dld_cookie(env, &activity);
            let _ = unsafe {
                env.set_rust_field(&*activity, jni_str!("eventLoopHandle"), sender.clone())
            };
            // Lets reqwest verify server certificates using Android's trust store.
            let context = env.new_local_ref(&*activity)?;
            rustls_platform_verifier::android::init_with_env(env, context)?;
            Ok((trace_output, android_storage_dir, dld_cookie))
        })
        .expect("JNI calls on the main thread must succeed");

    while !quit {
        let mut needs_redraw = false;
        app.poll_events(
            Some(
                next_frame_time
                    .and_then(|next| next.checked_duration_since(last_frame_time))
                    .unwrap_or_else(|| Duration::from_millis(100)),
            ),
            |event| {
                match event {
                    PollEvent::Main(event) => match event {
                        MainEvent::Destroy => {
                            if let Some(player) = playerbox.as_ref() {
                                let mut player_lock = player.player.lock().unwrap();
                                player_lock.flush_shared_objects();
                            }
                            quit = true;
                        }
                        MainEvent::WindowResized { .. } => {
                            if let Some(player) = playerbox.as_ref() {
                                let mut player_lock = player.player.lock().unwrap();
                                let window = native_window
                                    .as_ref()
                                    .expect("native_window should be Some for a WindowResized");
                                log::info!(
                                    "WindowResized: {} x {}",
                                    window.width(),
                                    window.height()
                                );
                                // Flash content already scales its 800x400 stage to the
                                // physical window. Applying Android density here would
                                // scale dynamic text a second time.
                                let viewport_scale_factor = 1.0;
                                let dimensions = ViewportDimensions {
                                    width: window.width() as u32,
                                    height: window.height() as u32,
                                    scale_factor: viewport_scale_factor,
                                };
                                player_lock.set_viewport_dimensions(dimensions);
                                needs_redraw = true;
                            }
                        }
                        MainEvent::Resume { .. } => {
                            if let Some(player) = playerbox.as_ref() {
                                if let Some(window) = native_window.as_ref() {
                                    // [NA] For some reason we can get negative sizes during a resume...
                                    if window.width() > 0 && window.height() > 0 {
                                        unsafe {
                                            let mut player = player
                                                .player
                                                .lock()
                                                .unwrap();

                                            let renderer = <dyn Any>::downcast_mut::<WgpuRenderBackend<SwapChainTarget>>(
                                                player.renderer_mut(),
                                            )
                                            .unwrap();

                                            renderer.recreate_surface_unsafe(
                                                wgpu::SurfaceTargetUnsafe::RawHandle {
                                                    raw_display_handle:
                                                        Some(RawDisplayHandle::Android(
                                                            AndroidDisplayHandle::new(),
                                                        )),
                                                    raw_window_handle: window
                                                        .window_handle()
                                                        .unwrap()
                                                        .into(),
                                                },
                                                (window.width() as u32, window.height() as u32),
                                            )
                                            .unwrap();
                                        }
                                        player.player.lock().unwrap().set_is_playing(true);
                                        needs_redraw = true;
                                    }
                                }
                            }
                        }
                        MainEvent::InitWindow { .. } => {
                            native_window = app.native_window();
                            let window = native_window
                                .as_ref()
                                .expect("native_window should be Some after InitWindow");
                            log::info!(
                                "Init window: {} x {} (is existing: {})",
                                window.width(),
                                window.height(),
                                playerbox.is_some()
                            );

                            if let Some(activeplayer) = &playerbox {
                                let mut player_lock = activeplayer.player.lock().unwrap();
                                unsafe {
                                    let renderer = <dyn Any>::downcast_mut::<WgpuRenderBackend<SwapChainTarget>>(
                                        player_lock.renderer_mut(),
                                    )
                                    .unwrap();

                                    renderer.recreate_surface_unsafe(
                                        wgpu::SurfaceTargetUnsafe::RawHandle {
                                            raw_display_handle: Some(RawDisplayHandle::Android(
                                                AndroidDisplayHandle::new(),
                                            )),
                                            raw_window_handle: window
                                                .window_handle()
                                                .unwrap()
                                                .into(),
                                        },
                                        (window.width() as u32, window.height() as u32),
                                    )
                                    .unwrap();
                                }
                                player_lock.set_is_playing(true);
                                needs_redraw = true;
                            } else {
                                log_rss("before initial player");
                                match create_player(
                                    &app,
                                    &sender,
                                    window,
                                    false,
                                    &trace_output,
                                    &android_storage_dir,
                                    &dld_cookie,
                                ) {
                                    Some(created) => {
                                        playerbox = Some(created);
                                        last_frame_time = Instant::now();
                                        next_frame_time = Some(Instant::now());
                                        log_rss("after initial player");
                                        log::info!("MOVIE STARTED");
                                    }
                                    None => {
                                        log::error!("Failed to create initial player");
                                    }
                                }
                            }
                        }
                        MainEvent::TerminateWindow { .. }  => {
                            if let Some(player) = playerbox.as_ref() {
                                let mut player_lock = player.player.lock().unwrap();
                                player_lock.set_is_playing(false);
                            }
                        }
                        MainEvent::InputAvailable => {
                            if let Ok(mut inputs) = app.input_events_iter() {
                                while inputs.next(|input| match input {
                                    InputEvent::MotionEvent(event) => {
                                        let window = native_window.as_ref().unwrap();
                                        let pointer = event.pointer_index();
                                        let pointer = event.pointer_at_index(pointer);
                                        let coords: (i32, i32) = get_loc_in_window(&app);
                                        let mut x = pointer.x() as f64 - coords.0 as f64;
                                        let mut y = pointer.y() as f64 - coords.1 as f64;
                                        let view_size = get_view_size(&app).unwrap();
                                        x = x * window.width() as f64 / view_size.0 as f64;
                                        y = y * window.height() as f64 / view_size.1 as f64;
                                        let action = event.action();
                                        let ruffle_event = match action {
                                            MotionAction::Down | MotionAction::PointerDown | MotionAction::ButtonPress => {
                                                PlayerEvent::MouseDown {
                                                    x,
                                                    y,
                                                    button: MouseButton::Left, // TODO
                                                    index: None, // TODO
                                                }
                                            }
                                            MotionAction::Up | MotionAction::PointerUp | MotionAction::ButtonRelease => {
                                                PlayerEvent::MouseUp {
                                                    x,
                                                    y,
                                                    button: MouseButton::Left, // TODO
                                                }
                                            }
                                            MotionAction::Move => PlayerEvent::MouseMove { x, y },
                                            _ => return InputStatus::Unhandled,
                                        };

                                        if let Some(player) = playerbox.as_ref() {
                                            let mut player = player.player.lock().unwrap();
                                            if matches!(
                                                action,
                                                MotionAction::Down
                                                    | MotionAction::PointerDown
                                                    | MotionAction::ButtonPress
                                                    | MotionAction::Up
                                                    | MotionAction::PointerUp
                                                    | MotionAction::ButtonRelease
                                            ) {
                                                player.handle_event(PlayerEvent::MouseMove { x, y });
                                            }
                                            player.handle_event(ruffle_event);
                                            needs_redraw = true;
                                        }

                                        InputStatus::Handled
                                    }
                                    InputEvent::KeyEvent(event) => {
                                        if let Some(player) = playerbox.as_ref() {
                                            let Some(key_descriptor) =
                                                android_key_event_to_ruffle_key_descriptor(event)
                                            else {
                                                return InputStatus::Unhandled;
                                            };
                                            let down;
                                            let ruffle_event = match event.action() {
                                                KeyAction::Down => {
                                                    down = true;
                                                    PlayerEvent::KeyDown {
                                                        key: key_descriptor,
                                                    }
                                                }
                                                KeyAction::Up => {
                                                    down = false;
                                                    PlayerEvent::KeyUp { key: key_descriptor }
                                                }
                                                _ => return InputStatus::Unhandled,
                                            };
                                            player
                                                .player
                                                .lock()
                                                .unwrap()
                                                .handle_event(ruffle_event);

                                            // TODO: Use `KeyEvent.unicode_char` when it's available:
                                            // https://github.com/rust-mobile/android-activity/issues/183
                                            if down {
                                                if let LogicalKey::Character(c) = key_descriptor.logical_key {
                                                    let event = PlayerEvent::TextInput { codepoint: c };
                                                    player.player.lock().unwrap().handle_event(event);
                                                }
                                            };

                                            needs_redraw = true;
                                        }

                                        InputStatus::Handled
                                    }
                                    _ => InputStatus::Unhandled,
                                }) {}
                            }
                        }
                        _ => {} // Something else happened but it's probably not important for now.
                    },
                    PollEvent::Wake => {} // A task tried to wake us, we'll recv it below
                    PollEvent::Timeout => {} // No events happened, we'll tick as normal below
                    _ => {}               // Unknown future event
                }
            },
        );

        match receiver.try_recv() {
            Err(_) => {}
            Ok(RuffleEvent::TaskPoll(task)) => {
                // Only run the task if it matches our current player;
                // otherwise it is stale, and should be cancelled (which
                // happens implicitly on drop).
                if let Some(player) = playerbox.as_ref() {
                    if *task.0.metadata() == player.id {
                        task.0.run();
                    }
                }
            }
            Ok(RuffleEvent::VirtualKeyEvent {
                down,
                key_descriptor,
            }) => {
                if let Some(player) = playerbox.as_ref() {
                    let event = if down {
                        PlayerEvent::KeyDown {
                            key: key_descriptor,
                        }
                    } else {
                        PlayerEvent::KeyUp {
                            key: key_descriptor,
                        }
                    };
                    player.player.lock().unwrap().handle_event(event);

                    if down {
                        // TODO: Add shift/capslock and pass in uppercase characters accordingly
                        if let LogicalKey::Character(c) = key_descriptor.logical_key {
                            let event = PlayerEvent::TextInput { codepoint: c };
                            player.player.lock().unwrap().handle_event(event);
                        }
                    }
                }
            }
            Ok(RuffleEvent::RunContextMenuCallback(index)) => {
                if let Some(player) = playerbox.as_ref() {
                    player
                        .player
                        .lock()
                        .unwrap()
                        .run_context_menu_callback(index);
                }
            }
            Ok(RuffleEvent::ClearContextMenu) => {
                if let Some(player) = playerbox.as_ref() {
                    player.player.lock().unwrap().clear_custom_menu_items();
                }
            }
            Ok(RuffleEvent::RequestContextMenu) => {
                if let Some(player) = playerbox.as_ref() {
                    log::warn!("preparing context menu!");
                    let items = player.player.lock().unwrap().prepare_context_menu();
                    with_activity(&app, |env, activity| {
                        JavaInterface::show_context_menu(env, activity, &items)
                    })
                    .unwrap();
                }
            }
            Ok(RuffleEvent::ExternalCallback {
                player_id,
                name,
                args,
            }) => {
                if let Some(player) = playerbox.as_ref() {
                    if player_id == player.id {
                        player
                            .player
                            .lock()
                            .unwrap()
                            .call_internal_interface(&name, args);
                        needs_redraw = true;
                    }
                }
            }
            Ok(RuffleEvent::HostCallback { name, args }) => {
                if let Some(player) = playerbox.as_ref() {
                    log::info!("Host callback -> Flash: {}", name);
                    player
                        .player
                        .lock()
                        .unwrap()
                        .call_internal_interface(&name, args);
                    needs_redraw = true;
                }
            }
            Ok(RuffleEvent::OpenWebPanel {
                player_id,
                expression,
                label,
                page_url,
            }) => {
                if playerbox
                    .as_ref()
                    .is_some_and(|player| player_id == player.id)
                {
                    with_activity(&app, |env, activity| {
                        JavaInterface::open_web_panel_with_url(
                            env,
                            activity,
                            &expression,
                            &label,
                            &page_url,
                        )
                    })
                    .unwrap();
                }
            }
            Ok(RuffleEvent::PlayReplay {
                record_json,
                replay_id,
            }) => {
                let record = match serde_json::from_str::<serde_json::Value>(&record_json) {
                    Ok(value) => value,
                    Err(error) => {
                        log::warn!("PlayReplay JSON failed: {}", error);
                        serde_json::Value::Null
                    }
                };
                if playerbox.is_some() {
                    let dispatch = dld_bridge::request_replay(record, replay_id);
                    log::info!(
                        "PlayReplay token={} reload={} send_now={}",
                        dispatch.token,
                        dispatch.reload,
                        dispatch.send_now
                    );
                    if dispatch.reload {
                        pending_replace = Some(PendingReplace {
                            replay: true,
                            started: Instant::now(),
                            last_log: Instant::now(),
                            stopped: false,
                        });
                        pending_fallback_token = Some(dispatch.token);
                    } else if dispatch.send_now {
                        if let Some(player) = playerbox.as_ref() {
                            if let Ok(mut player_lock) = player.player.lock() {
                                player_lock.call_internal_interface(
                                    "goToFight",
                                    vec![
                                        dld_bridge::json_to_external(dispatch.record),
                                        ruffle_core::external::Value::String(dispatch.replay_id),
                                        // Third arg flags a replay so the SWF uses replay UI
                                        // (hidden dead buttons, fast-forward) and keeps its own
                                        // result-screen close flow.
                                        ruffle_core::external::Value::Bool(true),
                                    ],
                                );
                            }
                        }
                    }
                    needs_redraw = true;
                    if !dispatch.send_now && dispatch.reload {
                        // Fallback is spawned once the rebuilt player exists (see
                        // pending_replace handling below).
                    } else if !dispatch.send_now {
                        if let Some(target_player_id) = playerbox.as_ref().map(|player| player.id) {
                            spawn_replay_fallback(&sender, target_player_id, dispatch.token);
                        }
                    }
                } else {
                    dld_bridge::exit_replay();
                    log::warn!("PlayReplay ignored: player is not ready");
                }
            }
            Ok(RuffleEvent::ExitReplay) => {
                if dld_bridge::exit_replay() && playerbox.is_some() {
                    if let Some(pending) = pending_replace.as_mut() {
                        pending.replay = false;
                    } else {
                        pending_replace = Some(PendingReplace {
                            replay: false,
                            started: Instant::now(),
                            last_log: Instant::now(),
                            stopped: false,
                        });
                    }
                }
            }
        }

        if let Some(pending) = pending_replace.as_mut() {
            let rebuild = match playerbox.as_ref() {
                Some(player) => {
                    if !pending.stopped {
                        pending.stopped = true;
                        if let Ok(mut player_lock) = player.player.lock() {
                            player_lock.set_is_playing(false);
                            player_lock.audio_mut().pause();
                        }
                    }
                    let strong = Arc::strong_count(&player.player);
                    if strong <= 1 {
                        true
                    } else {
                        if pending.last_log.elapsed() >= Duration::from_millis(500) {
                            pending.last_log = Instant::now();
                            log::info!(
                                "PendingReplace replay={} waiting strong_count={} elapsed={}ms",
                                pending.replay,
                                strong,
                                pending.started.elapsed().as_millis()
                            );
                        }
                        false
                    }
                }
                None => false,
            };
            if rebuild {
                let replay = pending.replay;
                pending_replace = None;
                log::info!("PendingReplace starting rebuild replay={}", replay);
                if replace_player(
                    &app,
                    &sender,
                    &mut playerbox,
                    native_window.as_ref(),
                    replay,
                    &trace_output,
                    &android_storage_dir,
                    &dld_cookie,
                ) {
                    needs_redraw = true;
                }
                if replay {
                    if let (Some(token), Some(player)) =
                        (pending_fallback_token.take(), playerbox.as_ref())
                    {
                        spawn_replay_fallback(&sender, player.id, token);
                    }
                } else {
                    pending_fallback_token = None;
                }
            } else if playerbox.is_some() {
                next_frame_time = Some(Instant::now() + Duration::from_millis(2));
                continue;
            }
        }

        let new_time = Instant::now();
        let dt = new_time.duration_since(last_frame_time).as_micros();
        if dt > 0 {
            last_frame_time = new_time;
            if let Some(player) = playerbox.as_ref() {
                if let Ok(mut player) = player.player.lock() {
                    player.tick(FloatDuration::from_millis(dt as f64 / 1000.0));
                    next_frame_time = Some(new_time + player.time_til_next_frame());
                    needs_redraw = player.needs_render();
                    let audio =
                        <dyn Any>::downcast_mut::<AAudioAudioBackend>(player.audio_mut()).unwrap();
                    audio.recreate_stream_if_needed();
                }
            } else {
                next_frame_time = None;
            }
        }

        if needs_redraw {
            if let Some(player) = playerbox.as_ref() {
                if let Ok(mut player) = player.player.lock() {
                    player.render();
                }
            }
        }
    }

    let _ = vm.attach_current_thread(|env| -> jni::errors::Result<()> {
        let activity = unsafe { env.as_cast_raw::<JObject>(&activity_raw) }?;
        // Ensure that we take the EventSender back, or we'll leak it
        let _: jni::errors::Result<EventSender> =
            unsafe { env.take_rust_field(&*activity, jni_str!("eventLoopHandle")) };
        Ok(())
    });
}

fn register_cjk_font_fallbacks(
    player: &mut Player,
    font_bytes: (
        Option<Vec<u8>>,
        Option<Vec<u8>>,
        Option<Vec<u8>>,
        Option<Vec<u8>>,
    ),
) {
    let (sans_bytes, serif_bytes, alibaba_regular, alibaba_bold) = font_bytes;
    let (Some(sans_bytes), Some(serif_bytes)) = (sans_bytes, serif_bytes) else {
        log::warn!("Bundled CJK compatibility font could not be loaded");
        return;
    };
    let sans: Arc<dyn AsRef<[u8]>> = Arc::new(sans_bytes);
    let serif: Arc<dyn AsRef<[u8]>> = Arc::new(serif_bytes);
    let alibaba_regular: Option<Arc<dyn AsRef<[u8]>>> =
        alibaba_regular.map(|bytes| Arc::new(bytes) as Arc<dyn AsRef<[u8]>>);
    let alibaba_bold: Option<Arc<dyn AsRef<[u8]>>> =
        alibaba_bold.map(|bytes| Arc::new(bytes) as Arc<dyn AsRef<[u8]>>);
    for name in [
        "Noto Sans CJK SC",
        "黑体",
        "微软雅黑",
        "微软雅黑 Bold",
        "Microsoft YaHei",
        "Arial",
        "汉仪菱心体简",
        "FZCuYuan-M03S",
        "方正胖娃_GBK",
        "方正胖娃简体",
        "方正粗圆简体",
        "方正综艺简体",
        "方正少儿_GBK",
        "宋体",
        "新宋体",
        "SimSun",
        "NSimSun",
        "SimHei",
        "仿宋",
        "FangSong",
        "楷体",
        "KaiTi",
        "幼圆",
        "YouYuan",
        "华文黑体",
        "华文细黑",
        "ＭＳ Ｐゴシック",
        "ＭＳ ゴシック",
        "MS Gothic",
    ] {
        for is_bold in [false, true] {
            player.register_device_font(FontDefinition::FontFile {
                name: name.to_string(),
                is_bold,
                is_italic: false,
                data: FontFileData::new_shared(sans.clone()),
                index: 0,
            });
        }
    }
    for name in [
        "阿里巴巴普惠体",
        "阿里巴巴普惠体 Bold",
        "阿里巴巴普惠体 Heavy",
        "阿里巴巴普惠体 Medium",
        "阿里巴巴普惠体 3 65 Medium",
        "阿里巴巴普惠体 3 75 SemiBold",
        "阿里巴巴普惠体 3 85 Bold",
        "阿里巴巴普惠体 3 95 ExtraBold",
        "阿里巴巴普惠体 3 105 Heavy",
        "阿里巴巴普惠体 3 115 Black",
        "造字工房典黑 粗体",
    ] {
        for is_bold in [false, true] {
            if let Some(data) = if is_bold {
                alibaba_bold.as_ref().or(alibaba_regular.as_ref())
            } else {
                alibaba_regular.as_ref().or(alibaba_bold.as_ref())
            } {
                player.register_device_font(FontDefinition::FontFile {
                    name: name.to_string(),
                    is_bold,
                    is_italic: false,
                    data: FontFileData::new_shared(data.clone()),
                    index: 0,
                });
            }
        }
    }
    for name in [
        "Noto Serif CJK SC",
        "SimSun",
        "宋体",
        "新宋体",
        "NSimSun",
        "Times New Roman",
    ] {
        for is_bold in [false, true] {
            player.register_device_font(FontDefinition::FontFile {
                name: name.to_string(),
                is_bold,
                is_italic: false,
                data: FontFileData::new_shared(serif.clone()),
                index: 0,
            });
        }
    }
    for default_font in [DefaultFont::Sans, DefaultFont::Typewriter, DefaultFont::JapaneseGothic, DefaultFont::JapaneseGothicMono] {
        player.set_default_font(
            default_font,
            vec!["Noto Sans CJK SC".to_string()],
        );
    }
    for default_font in [DefaultFont::Serif, DefaultFont::JapaneseMincho] {
        player.set_default_font(
            default_font,
            vec!["Noto Serif CJK SC".to_string()],
        );
    }
    log::info!("Loaded bundled CJK compatibility font");
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_keydown<'local>(
    mut unowned_env: EnvUnowned<'local>,
    this: JObject<'local>,
    key_tag: JString<'local>,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let tag = key_tag.try_to_string(env)?;

            let event_loop: MutexGuard<Sender<RuffleEvent>> =
                unsafe { env.get_rust_field(&this, jni_str!("eventLoopHandle")) }?;
            if let Some(desc) = key_tag_to_key_descriptor(&tag) {
                let _ = event_loop.send(RuffleEvent::VirtualKeyEvent {
                    down: true,
                    key_descriptor: desc,
                });
            }
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_keyup<'local>(
    mut unowned_env: EnvUnowned<'local>,
    this: JObject<'local>,
    key_tag: JString<'local>,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let tag = key_tag.try_to_string(env)?;

            let event_loop: MutexGuard<Sender<RuffleEvent>> =
                unsafe { env.get_rust_field(&this, jni_str!("eventLoopHandle")) }?;
            if let Some(desc) = key_tag_to_key_descriptor(&tag) {
                let _ = event_loop.send(RuffleEvent::VirtualKeyEvent {
                    down: false,
                    key_descriptor: desc,
                });
            }
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

/// Attaches the current thread to the JVM and runs `f` with the JNI environment and the activity.
///
/// Note: The activity can't be taken from `ndk_context`, because since android-activity 0.6.1,
/// that holds the `Application` instead.
pub fn with_activity<T>(
    app: &AndroidApp,
    f: impl FnOnce(&mut Env, &JObject) -> T,
) -> jni::errors::Result<T> {
    let vm = unsafe { JavaVM::from_raw(app.vm_as_ptr().cast()) };

    // This is a global reference, so it can only be borrowed, not wrapped as a local one.
    let activity_raw = app.activity_as_ptr() as jobject;

    vm.attach_current_thread(|env| {
        let activity = unsafe { env.as_cast_raw::<JObject>(&activity_raw) }?;
        Ok(f(env, &activity))
    })
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_requestContextMenu<'local>(
    mut unowned_env: EnvUnowned<'local>,
    this: JObject<'local>,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let event_loop: MutexGuard<Sender<RuffleEvent>> =
                unsafe { env.get_rust_field(&this, jni_str!("eventLoopHandle")) }?;
            let _ = event_loop.send(RuffleEvent::RequestContextMenu);
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_runContextMenuCallback<'local>(
    mut unowned_env: EnvUnowned<'local>,
    this: JObject<'local>,
    index: jint,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let event_loop: MutexGuard<Sender<RuffleEvent>> =
                unsafe { env.get_rust_field(&this, jni_str!("eventLoopHandle")) }?;
            let _ = event_loop.send(RuffleEvent::RunContextMenuCallback(index as usize));
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_clearContextMenu<'local>(
    mut unowned_env: EnvUnowned<'local>,
    this: JObject<'local>,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let event_loop: MutexGuard<Sender<RuffleEvent>> =
                unsafe { env.get_rust_field(&this, jni_str!("eventLoopHandle")) }?;
            let _ = event_loop.send(RuffleEvent::ClearContextMenu);
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

/// Strip any `a` query parameter from the movie URL.
///
/// The official web replay loads the root SWF with `a=replay`, which flips
/// `CompleteScreen.newWebReplay` and disables the SWF's own result-screen
/// close flow (the web page closes it instead). This port has no web page
/// layer, so the flag would leave the result screen's ❌ button dead. Replay
/// playback is driven entirely by `goToFight(record, id, true)` instead, so
/// the flashvar is never added.
fn strip_replay_param(mut movie_url: Url) -> Url {
    let pairs: Vec<(String, String)> = movie_url
        .query_pairs()
        .filter(|(key, _)| key != "a")
        .map(|(key, value)| (key.into_owned(), value.into_owned()))
        .collect();
    movie_url.set_query(None);
    if !pairs.is_empty() {
        movie_url.query_pairs_mut().extend_pairs(pairs);
    }
    movie_url
}

fn log_rss(tag: &str) {
    if let Ok(status) = std::fs::read_to_string("/proc/self/status") {
        let mut rss = String::new();
        let mut hwm = String::new();
        for line in status.lines() {
            if line.starts_with("VmRSS:") {
                rss = line.trim().to_string();
            } else if line.starts_with("VmHWM:") {
                hwm = line.trim().to_string();
            }
        }
        log::info!("[RSS] {} {} {}", tag, rss, hwm);
    }
}

/// Build a brand-new Ruffle `Player` (fresh AVM2 arena, movie library, renderer
/// and GL resources) on the given native window.
fn create_player(
    app: &AndroidApp,
    sender: &EventSender,
    window: &ndk::native_window::NativeWindow,
    replay: bool,
    trace_output: &Option<std::path::PathBuf>,
    android_storage_dir: &std::path::Path,
    dld_cookie: &str,
) -> Option<ActivePlayer> {
    let (swf_url, swf_bytes) = match with_activity(app, |env, activity| {
        (
            JavaInterface::get_swf_uri(env, activity),
            JavaInterface::get_swf_bytes(env, activity),
        )
    }) {
        Ok(value) => value,
        Err(error) => {
            log::error!("SWF lookup failed: {}", error);
            return None;
        }
    };
    let movie_url = Url::parse(&swf_url).unwrap_or_else(|error| {
        log::error!("Invalid SWF URL: {error}");
        Url::parse("https://fightimg.pet.qq.com/swf/gres/main/PetFunFight-v10.27.swf").unwrap()
    });
    let movie_url = strip_replay_param(movie_url);
    let dimensions = ViewportDimensions {
        width: window.width() as u32,
        height: window.height() as u32,
        scale_factor: 1.0,
    };

    let renderer = unsafe {
        WgpuRenderBackend::for_window_unsafe(
            wgpu::SurfaceTargetUnsafe::RawHandle {
                raw_display_handle: Some(RawDisplayHandle::Android(AndroidDisplayHandle::new())),
                raw_window_handle: window.window_handle().ok()?.into(),
            },
            (dimensions.width, dimensions.height),
            wgpu::Backends::GL,
            wgpu::PowerPreference::HighPerformance,
            None,
        )
    };
    let renderer = match renderer {
        Ok(renderer) => renderer,
        Err(error) => {
            log::error!("Failed to create wgpu renderer: {}", error);
            return None;
        }
    };

    let player_id = PlayerId::new();
    let future_spawner = AndroidExecutor {
        event_loop: sender.clone(),
        player_id,
    };
    let navigator = ExternalNavigatorBackend::new(
        movie_url.clone(),
        None,
        None,
        future_spawner,
        None,
        true,
        Default::default(),
        ruffle_core::backend::navigator::SocketMode::Allow,
        Rc::new(PlayingContent::DirectFile(ContentDescriptor::new_remote(
            movie_url.clone(),
        ))),
        AndroidNavigatorInterface,
    );
    let active = ActivePlayer {
        id: player_id,
        player: PlayerBuilder::new()
            .with_renderer(renderer)
            .with_audio(AAudioAudioBackend::new().unwrap())
            .with_storage(Box::new(DiskStorageBackend::new(
                android_storage_dir.to_path_buf(),
            )))
            .with_navigator(navigator)
            .with_log(FileLogBackend::new(trace_output.as_deref()))
            .with_default_font(true)
            .with_external_interface(Box::new(DldExternalInterface::new(
                dld_cookie.to_string(),
                sender.clone(),
                player_id,
            )))
            .with_frame_rate(Some(30.0))
            .with_video(ruffle_video_software::backend::SoftwareVideoBackend::new())
            .build(),
    };

    let compat_font = match with_activity(app, |env, activity| {
        (
            JavaInterface::get_compat_font_bytes(env, activity),
            JavaInterface::get_compat_serif_font_bytes(env, activity),
            JavaInterface::get_compat_alibaba_regular_bytes(env, activity),
            JavaInterface::get_compat_alibaba_bold_bytes(env, activity),
        )
    }) {
        Ok(value) => value,
        Err(error) => {
            log::error!("Compatibility font lookup failed: {}", error);
            return None;
        }
    };
    let mut player_lock = active.player.lock().unwrap();
    register_cjk_font_fallbacks(&mut player_lock, compat_font);
    log::info!("Root movie replay={} url={}", replay, movie_url);
    if let Some(bytes) = swf_bytes {
        match SwfMovieData::from_data(&bytes, movie_url.to_string(), None, None) {
            Ok(movie) => {
                player_lock.mutate_with_update_context(|context| {
                    context.set_root_movie(movie);
                });
            }
            Err(error) => {
                log::error!("Root SWF parse failed: {}", error);
                return None;
            }
        }
    } else {
        let params = vec![("wherefrom".to_string(), "31".to_string())];
        player_lock.fetch_root_movie(movie_url.to_string(), params, Box::new(|_| {}));
    }
    player_lock.set_is_playing(true); // Desktop player will auto-play.
    player_lock.set_letterbox(ruffle_core::config::Letterbox::On);
    player_lock.set_viewport_dimensions(dimensions);
    drop(player_lock);
    Some(active)
}

/// Safety net in case the replay-mode movie never reports `FightReady`.
fn spawn_replay_fallback(sender: &EventSender, target_player_id: PlayerId, token: u64) {
    let sender = sender.clone();
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_secs(12)).await;
        if let Some((record, replay_id)) = dld_bridge::take_pending_replay(token) {
            log::warn!("PlayReplay fallback dispatch token={}", token);
            sender.send(RuffleEvent::ExternalCallback {
                player_id: target_player_id,
                name: "goToFight".to_string(),
                args: vec![
                    dld_bridge::json_to_external(record),
                    ruffle_core::external::Value::String(replay_id),
                    ruffle_core::external::Value::Bool(true),
                ],
            });
        }
    });
}

/// Destroy the current `Player` and build a fresh one on the same window.
///
/// Ruffle's `replace_root_movie` does not clean up the previous stage/AVM2
/// state (see the FIXME in `context.rs`), which leaks hundreds of MB per
/// replay enter/exit. Recreating the whole player releases all old resources.
fn replace_player(
    app: &AndroidApp,
    sender: &EventSender,
    playerbox: &mut Option<ActivePlayer>,
    native_window: Option<&ndk::native_window::NativeWindow>,
    replay: bool,
    trace_output: &Option<std::path::PathBuf>,
    android_storage_dir: &std::path::Path,
    dld_cookie: &str,
) -> bool {
    let Some(window) = native_window else {
        log::error!("Cannot rebuild player: no native window");
        return false;
    };
    log_rss("before dropping old player");
    if let Some(old) = playerbox.take() {
        let strong = Arc::strong_count(&old.player);
        log::info!("Dropping player id={} strong_count={}", old.id.0, strong);
        drop(old);
    }
    log_rss("after dropping old player");
    match create_player(
        app,
        sender,
        window,
        replay,
        trace_output,
        android_storage_dir,
        dld_cookie,
    ) {
        Some(player) => {
            log::info!("Rebuilt player id={} replay={}", player.id.0, replay);
            log_rss("after rebuilt player");
            *playerbox = Some(player);
            true
        }
        None => {
            log::error!("Failed to rebuild player replay={}", replay);
            false
        }
    }
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_nativePlayReplay<'local>(
    mut unowned_env: EnvUnowned<'local>,
    this: JObject<'local>,
    record_json: JString<'local>,
    replay_id: JString<'local>,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let record_json = record_json.try_to_string(env)?;
            let replay_id = replay_id.try_to_string(env)?;
            let event_loop: MutexGuard<Sender<RuffleEvent>> =
                unsafe { env.get_rust_field(&this, jni_str!("eventLoopHandle")) }?;
            let _ = event_loop.send(RuffleEvent::PlayReplay {
                record_json,
                replay_id,
            });
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_nativeExitReplay<'local>(
    mut unowned_env: EnvUnowned<'local>,
    this: JObject<'local>,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let event_loop: MutexGuard<Sender<RuffleEvent>> =
                unsafe { env.get_rust_field(&this, jni_str!("eventLoopHandle")) }?;
            let _ = event_loop.send(RuffleEvent::ExitReplay);
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_nativeCallFlash<'local>(
    mut unowned_env: EnvUnowned<'local>,
    this: JObject<'local>,
    name: JString<'local>,
    json: JString<'local>,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let name = name.try_to_string(env)?;
            let json = json.try_to_string(env)?;
            let args = match serde_json::from_str::<serde_json::Value>(&json) {
                Ok(serde_json::Value::Array(values)) => values
                    .into_iter()
                    .map(dld_bridge::json_to_external)
                    .collect::<Vec<_>>(),
                Ok(value) => vec![dld_bridge::json_to_external(value)],
                Err(error) => {
                    log::warn!("Host callback JSON failed for {}: {}", name, error);
                    return Ok(());
                }
            };
            let event_loop: MutexGuard<Sender<RuffleEvent>> =
                unsafe { env.get_rust_field(&this, jni_str!("eventLoopHandle")) }?;
            let _ = event_loop.send(RuffleEvent::HostCallback { name, args });
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

#[no_mangle]
#[allow(clippy::missing_safety_doc)]
pub unsafe extern "C" fn Java_rs_ruffle_PlayerActivity_nativeInit<'local>(
    mut unowned_env: EnvUnowned<'local>,
    class: JClass<'local>,
    crash_callback: JObject<'local>,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> { native_init(env, &class, &crash_callback) })
        .resolve::<ThrowRuntimeExAndDefault>()
}

fn native_init(env: &mut Env, class: &JClass, crash_callback: &JObject) -> jni::errors::Result<()> {
    let crash_callback = env.new_global_ref(crash_callback)?;
    let jvm = env.get_java_vm()?;

    android_logger::init_once(
        android_logger::Config::default()
            .with_max_level(log::LevelFilter::Info)
            .with_tag("ruffle")
            .with_filter(
                android_logger::FilterBuilder::new()
                    .parse("warn,ruffle=info,swf=info")
                    .build(),
            ),
    );

    panic::set_hook(Box::new(move |info| {
        let backtrace = Backtrace::new();
        let thread = thread::current();
        let thread = thread.name().unwrap_or("<unnamed>");
        let message = match info.payload().downcast_ref::<&'static str>() {
            Some(s) => *s,
            None => match info.payload().downcast_ref::<String>() {
                Some(s) => &**s,
                None => "Box<Any>",
            },
        };

        let full = match info.location() {
            Some(location) => format!(
                "thread '{}' panicked at '{}': {}:{}\n{:?}",
                thread,
                message,
                location.file(),
                location.line(),
                backtrace
            ),
            None => format!(
                "thread '{}' panicked at '{}'\n{:?}",
                thread, message, backtrace
            ),
        };
        log::error!(target: "panic","{}", full);

        // Any exception already pending on this thread is stashed by the attachment while the
        // callback runs, and re-thrown afterwards, so java will still discover it on their own.
        let result = jvm.attach_current_thread(|env| -> jni::errors::Result<()> {
            let java_message = env.new_string(full)?;
            env.call_method(
                &*crash_callback,
                jni_str!("onCrash"),
                jni_sig!("(Ljava/lang/String;)V"),
                &[(&java_message).into()],
            )?;
            Ok(())
        });
        if let Err(e) = result {
            log::error!(target: "panic", "Failed to report crash to java: {}", e);
        }
    }));

    JavaInterface::init(env, class);
    Ok(())
}

fn get_loc_in_window(app: &AndroidApp) -> (i32, i32) {
    // no worky :(
    //ndk_glue::native_activity().show_soft_input(true);

    with_activity(app, JavaInterface::get_loc_in_window).unwrap()
}

fn get_view_size(app: &AndroidApp) -> Result<(i32, i32), Box<dyn std::error::Error>> {
    let size = with_activity(app, |env, activity| {
        let width = JavaInterface::get_surface_width(env, activity);
        let height = JavaInterface::get_surface_height(env, activity);
        (width, height)
    })?;

    Ok(size)
}

#[no_mangle]
fn android_main(app: AndroidApp) {
    log::info!("Starting android_main...");
    // Must happen before any reqwest client is built (e.g. by the navigator backend).
    let _ = rustls::crypto::ring::default_provider().install_default();
    run(app);
}
