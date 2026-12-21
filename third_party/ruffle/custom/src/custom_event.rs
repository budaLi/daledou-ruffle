//! Custom event type for Ruffle on Android

use ruffle_core::events::KeyDescriptor;
use ruffle_core::external::Value as ExternalValue;

use crate::{PlayerId, PlayerRunnable};

/// User-defined events.
pub enum RuffleEvent {
    /// Indicates that a task is ready to be polled.
    TaskPoll(PlayerRunnable),
    VirtualKeyEvent {
        down: bool,
        key_descriptor: KeyDescriptor,
    },
    RunContextMenuCallback(usize),
    ClearContextMenu,
    RequestContextMenu,
    ExternalCallback {
        player_id: PlayerId,
        name: String,
        args: Vec<ExternalValue>,
    },
    HostCallback {
        name: String,
        args: Vec<ExternalValue>,
    },
    OpenWebPanel {
        player_id: PlayerId,
        expression: String,
        label: String,
        page_url: String,
    },
    PlayReplay {
        record_json: String,
        replay_id: String,
    },
    ExitReplay,
}
