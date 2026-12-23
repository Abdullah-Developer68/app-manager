use super::clientside::{CopyAnswered, SelectionEvents};
use super::{InnerServerState, MyWorld, ServerState};
use crate::{X11Selection, XConnection};
use log::{info, warn};
use rustix::event::{PollFd, PollFlags, Timespec, poll};
use smithay_client_toolkit::data_device_manager::ReadPipe;
use wayland_client::globals::GlobalList;
use wayland_client::protocol::wl_seat::WlSeat;
use wayland_client::{Connection, Proxy, QueueHandle};

use smithay_client_toolkit::data_device_manager::{
    DataDeviceManagerState, data_device::DataDevice,
    data_offer::SelectionOffer as WlSelectionOffer, data_source::CopyPasteSource,
};
use smithay_client_toolkit::primary_selection::PrimarySelectionManagerState;
use smithay_client_toolkit::primary_selection::device::PrimarySelectionDevice;
use smithay_client_toolkit::primary_selection::offer::PrimarySelectionOffer;
use smithay_client_toolkit::primary_selection::selection::PrimarySelectionSource;
use std::io::Read;
use std::rc::{Rc, Weak};

pub(super) struct SelectionStates<S: X11Selection> {
    clipboard: Option<SelectionState<S, Clipboard>>,
    primary: Option<SelectionState<S, Primary>>,
}

impl<S: X11Selection> SelectionStates<S> {
    pub fn new(global_list: &GlobalList, qh: &QueueHandle<MyWorld>) -> Self {
        Self {
            clipboard: DataDeviceManagerState::bind(global_list, qh)
                .inspect_err(|e| {
                    warn!("Could not bind data device manager ({e:?}). Clipboard will not work.")
                })
                .ok()
                .map(SelectionState::new),
            primary: PrimarySelectionManagerState::bind(global_list, qh)
                .inspect_err(|_| info!("Primary selection unsupported."))
                .ok()
                .map(SelectionState::new),
        }
    }

    pub fn seat_created(&mut self, qh: &QueueHandle<MyWorld>, seat: &WlSeat) {
        if let Some(c) = &mut self.clipboard {
            c.device = Some(c.manager.get_data_device(qh, seat));
        }

        if let Some(d) = &mut self.primary {
            d.device = Some(d.manager.get_selection_device(qh, seat));
        }
    }
}

enum SelectionData<S: X11Selection, T: SelectionType> {
    X11 { inner: T::Source, data: Weak<S> },
    Foreign(ForeignSelection<T>),
}

struct SelectionState<S: X11Selection, T: SelectionType> {
    manager: T::Manager,
    device: Option<T::DataDevice>,
    source: Option<SelectionData<S, T>>,
}

impl<S: X11Selection, T: SelectionType> SelectionState<S, T> {
    fn new(manager: T::Manager) -> Self {
        Self {
            manager,
            device: None,
            source: None,
        }
    }
}

impl<S: X11Selection> InnerServerState<S> {
    pub(super) fn handle_selection_events(&mut self) {
        self.handle_impl::<Clipboard>();
        self.handle_impl::<Primary>();
    }

    fn handle_impl<T: SelectionType>(&mut self) {
        let Some(state) = T::selection_state(&mut self.selection_states) else {
            return;
        };

        let events = T::get_events(&mut self.world);

        for (mime_type, fd) in std::mem::take(&mut events.requests) {
            if let Some(SelectionData::X11 { data, .. }) = &state.source
                && let Some(data) = data.upgrade()
            {
                data.write_to(&mime_type, fd);
            }
        }

        if events.cancelled {
            state.source = None;
            events.cancelled = false;
        }

        if let Some(offer) = T::take_offer(&mut events.offer) {
            let mime_types = T::get_mimes(&offer);
            // The desktop offers us our own copies as well. Anything else is newer than what we have, even if
            // nothing was said about ours: copies made in the background are dropped without a word.
            if !mime_types.contains(&own_mark()) {
                state.source = Some(SelectionData::Foreign(ForeignSelection {
                    mime_types,
                    inner: offer,
                }));
            }
        }
    }

    pub(crate) fn set_selection_source<T: SelectionType>(&mut self, selection: &Rc<S>) {
        if let Some(state) = T::selection_state(&mut self.selection_states) {
            // Without a serial the desktop would not take it, and would not say when something else is copied either.
            let Some(serial) = self.last_kb_serial.as_ref().map(|(_seat, serial)| *serial) else {
                state.source = None;
                return;
            };
            let mark = own_mark();
            let mut mime_types = selection.mime_types();
            mime_types.push(&mark);
            let src = T::create_source(&state.manager, &self.qh, mime_types);
            let data = SelectionData::X11 {
                inner: src,
                data: Rc::downgrade(selection),
            };
            let SelectionData::X11 { inner, .. } = state.source.insert(data) else {
                unreachable!();
            };
            if let Some(device) = &state.device {
                T::set_selection(inner, device, serial);
                if let Some(backend) = self.xdg_wm_base.backend().upgrade() {
                    let events = T::get_events(&mut self.world);
                    events.offer = None;
                    events.unanswered += 1;
                    let display = Connection::from_backend(backend).display();
                    display.sync(&self.qh, T::ANSWERED);
                }
            }
        }
    }

    pub(crate) fn new_selection<T: SelectionType>(&mut self) -> Option<ForeignSelection<T>> {
        T::selection_state(&mut self.selection_states)
            .as_mut()
            .and_then(|state| {
                state.source.take().and_then(|s| match s {
                    SelectionData::Foreign(f) => Some(f),
                    SelectionData::X11 { .. } => {
                        state.source = Some(s);
                        None
                    }
                })
            })
    }
}

/// The name of a type that is only added to our own copies, to know them again.
fn own_mark() -> String {
    format!("application/x-app-layer-{}", std::process::id())
}

/// How long the other side of a copy may do nothing. No window gets its events in the meantime.
pub(crate) const SELECTION_PATIENCE: Timespec = Timespec {
    tv_sec: 2,
    tv_nsec: 0,
};

pub struct ForeignSelection<T: SelectionType> {
    pub mime_types: Box<[String]>,
    inner: T::Offer,
}

#[allow(private_bounds)]
impl<T: SelectionType> ForeignSelection<T> {
    pub(crate) fn receive(
        &self,
        mime_type: String,
        state: &ServerState<impl XConnection>,
    ) -> std::io::Result<Vec<u8>> {
        let mut pipe = T::receive_offer(&self.inner, mime_type)?;
        state.queue.flush().map_err(std::io::Error::other)?;
        let mut data = Vec::new();
        let mut part = vec![0; 64 * 1024];
        loop {
            let mut fds = [PollFd::new(&pipe, PollFlags::IN)];
            if poll(&mut fds, Some(&SELECTION_PATIENCE))? == 0 {
                return Err(std::io::ErrorKind::TimedOut.into());
            }
            match pipe.read(&mut part)? {
                0 => return Ok(data),
                n => data.extend_from_slice(&part[..n]),
            }
        }
    }
}

#[allow(private_bounds, private_interfaces)]
pub trait SelectionType: Sized {
    type Source;
    type Offer;
    type Manager;
    type DataDevice;
    const ANSWERED: CopyAnswered;

    // The methods in this trait shouldn't be used outside of this file.

    fn selection_state<S: X11Selection>(
        state: &mut SelectionStates<S>,
    ) -> &mut Option<SelectionState<S, Self>>;

    fn create_source(
        manager: &Self::Manager,
        qh: &QueueHandle<MyWorld>,
        mime_types: Vec<&str>,
    ) -> Self::Source;

    fn set_selection(source: &Self::Source, device: &Self::DataDevice, serial: u32);

    fn get_events(world: &mut MyWorld) -> &mut SelectionEvents<Self::Offer>;

    fn receive_offer(offer: &Self::Offer, mime_type: String) -> std::io::Result<ReadPipe>;

    fn take_offer(offer: &mut Option<Self::Offer>) -> Option<Self::Offer> {
        offer.take()
    }

    fn get_mimes(offer: &Self::Offer) -> Box<[String]>;
}

pub enum Clipboard {}
pub enum Primary {}

#[allow(private_bounds, private_interfaces)]
impl SelectionType for Clipboard {
    type Source = CopyPasteSource;
    type Offer = WlSelectionOffer;
    type Manager = DataDeviceManagerState;
    type DataDevice = DataDevice;
    const ANSWERED: CopyAnswered = CopyAnswered::Clipboard;

    fn selection_state<S: X11Selection>(
        state: &mut SelectionStates<S>,
    ) -> &mut Option<SelectionState<S, Self>> {
        &mut state.clipboard
    }

    fn create_source(
        manager: &Self::Manager,
        qh: &QueueHandle<MyWorld>,
        mime_types: Vec<&str>,
    ) -> Self::Source {
        manager.create_copy_paste_source(qh, mime_types)
    }

    fn set_selection(source: &Self::Source, device: &Self::DataDevice, serial: u32) {
        source.set_selection(device, serial);
    }

    fn get_events(world: &mut MyWorld) -> &mut SelectionEvents<Self::Offer> {
        &mut world.clipboard
    }

    fn take_offer(offer: &mut Option<Self::Offer>) -> Option<Self::Offer> {
        offer.take().filter(|offer| offer.inner().is_alive())
    }

    fn get_mimes(offer: &Self::Offer) -> Box<[String]> {
        offer.with_mime_types(|mimes| mimes.into())
    }

    fn receive_offer(offer: &Self::Offer, mime_type: String) -> std::io::Result<ReadPipe> {
        offer.receive(mime_type).map_err(|e| {
            use smithay_client_toolkit::data_device_manager::data_offer::DataOfferError;
            match e {
                DataOfferError::InvalidReceive => std::io::Error::from(std::io::ErrorKind::Other),
                DataOfferError::Io(e) => e,
            }
        })
    }
}

#[allow(private_bounds, private_interfaces)]
impl SelectionType for Primary {
    type Source = PrimarySelectionSource;
    type Offer = PrimarySelectionOffer;
    type Manager = PrimarySelectionManagerState;
    type DataDevice = PrimarySelectionDevice;
    const ANSWERED: CopyAnswered = CopyAnswered::Primary;

    fn selection_state<S: X11Selection>(
        state: &mut SelectionStates<S>,
    ) -> &mut Option<SelectionState<S, Self>> {
        &mut state.primary
    }

    fn create_source(
        manager: &Self::Manager,
        qh: &QueueHandle<MyWorld>,
        mime_types: Vec<&str>,
    ) -> Self::Source {
        manager.create_selection_source(qh, mime_types)
    }

    fn set_selection(source: &Self::Source, device: &Self::DataDevice, serial: u32) {
        source.set_selection(device, serial);
    }

    fn get_events(world: &mut MyWorld) -> &mut SelectionEvents<Self::Offer> {
        &mut world.primary
    }

    fn receive_offer(offer: &Self::Offer, mime_type: String) -> std::io::Result<ReadPipe> {
        offer.receive(mime_type)
    }

    fn get_mimes(offer: &Self::Offer) -> Box<[String]> {
        offer.with_mime_types(|mimes| mimes.into())
    }
}
