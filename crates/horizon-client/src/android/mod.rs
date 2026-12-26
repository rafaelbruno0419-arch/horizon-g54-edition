//! The app around the game: logcat, the activity's Java side, the folders,
//! and the launcher that runs before the game in the same window.
pub mod backend;
mod controls;
mod draw;
pub mod install;
pub mod jni;
mod launcher;
mod logcat;
mod shell;
mod ui;
mod update;

use winit::event_loop::EventLoop;
use winit::platform::android::EventLoopBuilderExtAndroid;
use winit::platform::android::activity::AndroidApp;

/// This build of the app: android/build.sh names it, so a new APK unpacks its files again.
pub const BUILD: &str = match option_env!("HORIZON_ANDROID_BUILD") {
    Some(build) => build,
    None => env!("CARGO_PKG_VERSION"),
};

/// The last game's crash, written when it stopped with an error.
fn take_crash(paths: &install::Paths) -> Option<String> {
    let file = paths.data.join("last-crash.txt");
    let text = std::fs::read_to_string(&file).ok()?;
    let _ = std::fs::remove_file(file);
    Some(text)
}

#[allow(unsafe_code)]
pub fn main(app: AndroidApp) {
    logcat::redirect();
    jni::set_activity(&app);
    let paths = install::Paths::new(&app);
    backend::set_data_dir(paths.data.clone());
    for dir in [&paths.data, &paths.home, &paths.cache] {
        let _ = std::fs::create_dir_all(dir);
    }
    for (key, value) in install::java_environment(&paths) {
        // SAFETY: no other thread reads the environment yet (the logcat
        // thread only copies a pipe).
        unsafe { std::env::set_var(key, value) };
    }
    // SAFETY: as above.
    unsafe { std::env::set_var("HORIZON_HOME", &paths.home) };
    let _ = std::env::set_current_dir(&paths.home);
    // Moto G54 5G (Dimensity 7020 + IMG BXM-8-256 PowerVR) first-start defaults:
    // balanced view distance, hardware-friendly leaf/entity/particle culling,
    // dynamic resolution floor at 85% targeting 60 FPS and live FPS + 1% low HUD.
    let options = paths.home.join("options.txt");
    if !options.exists() {
        let _ = std::fs::write(
            &options,
            "renderDistance:8\nsimulationDistance:6\nmaxFps:60\nentityShadows:false\nmipmapLevels:2\nrenderClouds:\"fast\"\n",
        );
    }
    let graphics = paths.home.join(horizon_client::graphics::FILE);
    if !graphics.exists() {
        let _ = std::fs::write(
            &graphics,
            "caveCulling:true\nentityCulling:async\nparticleCulling:async\nleafCulling:solid\nbatchTranslucent:true\nresolutionScale:85\ndynamicResolution:true\ntargetFps:60\noverlay:fps\npresentMode:fifo\n",
        );
    }
    // In-app A/B toggle for PowerVR optimizations (`g54PowerVrOpt:false` disables them).
    if horizon_client::ui_theme::preference(&paths.home, "g54PowerVrOpt").as_deref() == Some("false") {
        // SAFETY: called before worker threads or the renderer are created.
        unsafe { std::env::set_var("HORIZON_POWERVR_OPT", "0") };
    }
    let refresh = horizon_client::ui_theme::preference(&paths.home, "g54RefreshHz")
        .unwrap_or_else(|| "auto".into());
    jni::platform("refresh_rate", &refresh);
    horizon_client::telemetry::mark_start();
    crate::entry::android_setup();
    horizon_client::logging::init(&paths.home, "Render thread");
    horizon_client::crash::install(paths.home.clone(), "client");
    jni::install_clipboard();
    log::info!(
        "Horizon G54 Edition {BUILD} on {} ({}Hz, PowerVR opt {})",
        jni::platform("model", "").unwrap_or_default(),
        jni::platform("refresh_rate_hz", "").unwrap_or_else(|| "?".into()),
        if std::env::var("HORIZON_POWERVR_OPT").as_deref() == Ok("0") {
            "OFF (A/B baseline)"
        } else {
            "ON"
        }
    );
    let crash = take_crash(&paths);
    let event_loop = match EventLoop::builder().with_android_app(app.clone()).build() {
        Ok(event_loop) => event_loop,
        Err(e) => {
            log::error!("Horizon: no event loop: {e}");
            return;
        }
    };
    jni::set_wake(event_loop.create_proxy());
    let data = paths.data.clone();
    let home = paths.home.clone();
    let mut shell = shell::Shell::new(launcher::Launcher::new(app, paths, crash));
    if let Err(e) = event_loop.run_app(&mut shell) {
        log::error!("Horizon: the event loop stopped: {e}");
    }
    if let Some(error) = shell.error.take() {
        log::error!("Horizon: {error}");
        horizon_client::crash::report_error(&home, "client", &*error);
        let _ = std::fs::write(data.join("last-crash.txt"), error.to_string());
    }
    horizon_client::logging::flush();
    // A finished activity's process may host the next one, which needs a new
    // event loop: winit makes only one per process. `_exit` skips the C++
    // exit handlers, which the activity's UI threads still running crash in.
    // SAFETY: the game saved and the log is flushed; nothing is left to run.
    unsafe { libc::_exit(0) }
}
