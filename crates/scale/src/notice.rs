//! A notification of the desktop: nobody sees what a program started from the menu prints.

pub fn show(title: &str, text: &str) {
    let hints = std::collections::HashMap::<&str, zbus::zvariant::Value>::new();
    let body = ("App Terminator", 0u32, "app-terminator", title, text, Vec::<&str>::new(), hints, -1i32);
    let sent = zbus::blocking::Connection::session().and_then(|bus| {
        let to = Some("org.freedesktop.Notifications");
        bus.call_method(to, "/org/freedesktop/Notifications", to, "Notify", &body)
    });
    if let Err(problem) = sent {
        eprintln!("app-terminator-scale: {title}. {text} ({problem})");
    }
}
