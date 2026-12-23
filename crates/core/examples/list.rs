//! Prints what the app would show: `list` for every application, `list NAME` for what removing one would do. Changes nothing.

use app_terminator_core::{env::Env, human_size, plan, scan};

fn main() {
    let env = Env::system();
    let start = std::time::Instant::now();
    let apps = scan::scan(&env);
    let took = start.elapsed();
    let wanted = std::env::args().nth(1);
    for app in &apps {
        if let Some(name) = &wanted {
            if !app.name.eq_ignore_ascii_case(name) && app.identifier() != *name {
                continue;
            }
            println!("{app:#?}");
            match plan::make(app, &apps, &env) {
                Ok(plan) => println!("{plan:#?}"),
                Err(error) => println!("refused: {error}"),
            }
        } else {
            println!(
                "{:<9} {:<34} {:<40} {:>9} {}{}{}{}",
                app.source.label(),
                app.name.chars().take(34).collect::<String>(),
                app.identifier().chars().take(40).collect::<String>(),
                app.size.map(human_size).unwrap_or_default(),
                if app.icon.is_none() { "[no icon] " } else { "" },
                if app.command_line { "[cli] " } else { "" },
                app.locked.as_ref().map(|l| format!("[locked: {l}] ")).unwrap_or_default(),
                app.note.as_deref().unwrap_or(""),
            );
        }
    }
    println!("{} applications in {took:.0?}", apps.len());
}
