use super::XState;
use log::warn;
use xcb::x;

impl XState {
    pub(super) fn update_resource(&self, name: &str, value: &str) {
        // Other clients may replace the resource database so don't cache its contents
        let reply = self
            .connection
            .wait_for_reply(self.connection.send_request(&x::GetProperty {
                delete: false,
                window: self.root,
                property: self.atoms.resource_manager,
                r#type: x::ATOM_STRING,
                long_offset: 0,
                long_length: u32::MAX,
            }))
            .unwrap();

        let resources = match reply.r#type() {
            x::ATOM_NONE => &[],
            x::ATOM_STRING => reply.value::<u8>(),
            other => {
                warn!("RESOURCE_MANAGER has unexpected type {other:?}");
                return;
            }
        };

        let entry = format!("{name}:\t{value}");
        let mut updated = Vec::with_capacity(resources.len() + entry.len() + 1);
        let mut replaced = false;

        for line in resources.split_inclusive(|byte| *byte == b'\n') {
            let resource_name = line
                .iter()
                .position(|byte| *byte == b':')
                .map(|separator| line[..separator].trim_ascii());
            match resource_name {
                Some(found) if found == name.as_bytes() => {
                    if !replaced {
                        updated.extend_from_slice(entry.as_bytes());
                        if line.ends_with(b"\n") {
                            updated.push(b'\n');
                        }
                        replaced = true;
                    }
                }
                _ => updated.extend_from_slice(line),
            }
        }

        if !replaced {
            if !updated.is_empty() && !updated.ends_with(b"\n") {
                updated.push(b'\n');
            }
            updated.extend_from_slice(entry.as_bytes());
            updated.push(b'\n');
        }

        self.connection
            .send_and_check_request(&x::ChangeProperty {
                window: self.root,
                mode: x::PropMode::Replace,
                property: self.atoms.resource_manager,
                r#type: x::ATOM_STRING,
                data: &updated,
            })
            .unwrap();
    }
}
