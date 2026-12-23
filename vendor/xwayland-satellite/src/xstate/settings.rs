use super::XState;
use crate::{AppSettings, SettingValue};
use log::warn;
use std::collections::HashMap;
use xcb::x;

impl XState {
    pub(crate) fn set_xsettings_owner(&self) {
        self.connection
            .send_and_check_request(&x::SetSelectionOwner {
                owner: self.settings.window,
                selection: self.atoms.xsettings,
                time: x::CURRENT_TIME,
            })
            .unwrap();
        let reply = self
            .connection
            .wait_for_reply(self.connection.send_request(&x::GetSelectionOwner {
                selection: self.atoms.xsettings,
            }))
            .unwrap();

        if reply.owner() != self.settings.window {
            warn!(
                "Could not get XSETTINGS selection (owned by {:?})",
                reply.owner()
            );
        }
    }

    /// Sets the text size and looks once, before any app has started.
    pub(crate) fn apply_app_settings(&mut self, app: &AppSettings) {
        for (name, value) in &app.xsettings {
            self.settings.set(name, value.clone());
        }
        for (name, value) in &app.resources {
            self.update_resource(name, value);
        }
        self.update_global_scale(app.scale);
        if let Some(name) = &app.desktop {
            self.connection
                .send_and_check_request(&x::ChangeProperty {
                    mode: x::PropMode::Replace,
                    window: self.wm_window,
                    property: self.atoms.net_wm_name,
                    r#type: self.atoms.utf8_string,
                    data: name.as_bytes(),
                })
                .unwrap();
        }
    }

    pub(crate) fn update_global_scale(&mut self, scale: f64) {
        self.settings.set_scale(scale);
        self.connection
            .send_and_check_request(&x::ChangeProperty {
                window: self.settings.window,
                mode: x::PropMode::Replace,
                property: self.atoms.xsettings_settings,
                r#type: self.atoms.xsettings_settings,
                data: &self.settings.as_data(),
            })
            .unwrap();
        self.update_resource("Xft.dpi", &self.settings.xft_dpi().to_string());
    }
}

/// The DPI consider 1x scale by X11.
const DEFAULT_DPI: i32 = 96;
/// I don't know why, but the DPI related xsettings seem to
/// divide the DPI by 1024.
const DPI_SCALE_FACTOR: i32 = 1024;

const XFT_DPI: &str = "Xft/DPI";
const GDK_WINDOW_SCALE: &str = "Gdk/WindowScalingFactor";
const GDK_UNSCALED_DPI: &str = "Gdk/UnscaledDPI";

pub(super) struct Settings {
    window: x::Window,
    serial: u32,
    settings: HashMap<String, Setting>,
}

struct Setting {
    value: SettingValue,
    last_change_serial: u32,
}

mod setting_type {
    pub const INTEGER: u8 = 0;
    pub const STRING: u8 = 1;
}

impl Settings {
    pub(super) fn new(connection: &xcb::Connection, atoms: &super::Atoms, root: x::Window) -> Self {
        let window = connection.generate_id();
        connection
            .send_and_check_request(&x::CreateWindow {
                wid: window,
                width: 1,
                height: 1,
                depth: 0,
                parent: root,
                x: 0,
                y: 0,
                border_width: 0,
                class: x::WindowClass::InputOnly,
                visual: x::COPY_FROM_PARENT,
                value_list: &[],
            })
            .expect("Couldn't create window for settings");

        let mut s = Settings {
            window,
            serial: 0,
            settings: HashMap::new(),
        };
        s.set_all_dpi(DEFAULT_DPI * DPI_SCALE_FACTOR, 1);

        connection
            .send_and_check_request(&x::ChangeProperty {
                window,
                mode: x::PropMode::Replace,
                property: atoms.xsettings_settings,
                r#type: atoms.xsettings_settings,
                data: &s.as_data(),
            })
            .unwrap();

        s
    }

    fn as_data(&self) -> Vec<u8> {
        // https://specifications.freedesktop.org/xsettings-spec/0.5/#format

        let mut data = vec![
            // GTK seems to use this value for byte order from the X.h header,
            // so I assume I can use it too.
            x::ImageOrder::LsbFirst as u8,
            // unused
            0,
            0,
            0,
        ];

        data.extend_from_slice(&self.serial.to_le_bytes());
        data.extend_from_slice(&(self.settings.len() as u32).to_le_bytes());

        fn insert_with_padding(data: &[u8], out: &mut Vec<u8>) {
            out.extend_from_slice(data);
            // See https://x.org/releases/X11R7.7/doc/xproto/x11protocol.html#Syntactic_Conventions_b
            let num_padding_bytes = (4 - (data.len() % 4)) % 4;
            out.extend(std::iter::repeat_n(0, num_padding_bytes));
        }

        for (name, setting) in &self.settings {
            let kind = match setting.value {
                SettingValue::Integer(_) => setting_type::INTEGER,
                SettingValue::Text(_) => setting_type::STRING,
            };
            data.extend_from_slice(&[kind, 0]);
            data.extend_from_slice(&(name.len() as u16).to_le_bytes());
            insert_with_padding(name.as_bytes(), &mut data);
            data.extend_from_slice(&setting.last_change_serial.to_le_bytes());
            match &setting.value {
                SettingValue::Integer(value) => data.extend_from_slice(&value.to_le_bytes()),
                SettingValue::Text(text) => {
                    data.extend_from_slice(&(text.len() as u32).to_le_bytes());
                    insert_with_padding(text.as_bytes(), &mut data);
                }
            }
        }

        data
    }

    fn set(&mut self, name: &str, value: SettingValue) {
        let setting = Setting {
            value,
            last_change_serial: self.serial,
        };
        self.settings.insert(name.to_string(), setting);
    }

    // Gdk/WindowScalingFactor + Gdk/UnscaledDPI is identical to setting
    // GDK_SCALE = scale and then GDK_DPI_SCALE = 1 / scale.
    fn set_all_dpi(&mut self, dpi: i32, window_scale: i32) {
        self.set(XFT_DPI, SettingValue::Integer(dpi));
        self.set(GDK_UNSCALED_DPI, SettingValue::Integer(dpi / window_scale));
        self.set(GDK_WINDOW_SCALE, SettingValue::Integer(window_scale));
    }

    fn set_scale(&mut self, scale: f64) {
        self.serial += 1;
        let scale = scale.max(1.0);
        let dpi = (scale * DEFAULT_DPI as f64 * DPI_SCALE_FACTOR as f64).round() as i32;
        self.set_all_dpi(dpi, scale as i32);
    }

    fn xft_dpi(&self) -> i32 {
        match self.settings.get(XFT_DPI) {
            Some(Setting {
                value: SettingValue::Integer(dpi),
                ..
            }) => (*dpi as f64 / DPI_SCALE_FACTOR as f64).round() as i32,
            _ => DEFAULT_DPI,
        }
    }
}
